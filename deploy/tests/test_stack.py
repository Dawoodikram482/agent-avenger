"""The deploy stack stays private, pinned and wired the way the VM and the docs expect.

Run with: uv run poe check   (CI runs the same)
"""

import json
import re
import shutil
import subprocess
from pathlib import Path
from typing import Any

import pytest
import yaml

DEPLOY = Path(__file__).resolve().parents[1]
ROOT = DEPLOY.parent
WORKFLOWS = DEPLOY / "n8n" / "workflows"
OURS = ("ingest", "mcp", "sql", "agent", "ui")


def load(path: Path) -> dict[str, Any]:
    data: dict[str, Any] = yaml.safe_load(path.read_text(encoding="utf-8"))
    return data


def services() -> dict[str, dict[str, Any]]:
    return load(DEPLOY / "compose.yaml")["services"]


def env(name: str) -> dict[str, str]:
    return {k: str(v) for k, v in services()[name].get("environment", {}).items()}


def test_every_port_is_bound_to_localhost_only() -> None:
    for name, service in services().items():
        for port in service.get("ports", []):
            assert port.startswith("127.0.0.1:"), f"{name} publishes {port} beyond this machine"


@pytest.mark.parametrize("name", OURS)
def test_our_services_run_released_images_pinned_to_a_version(name: str) -> None:
    image = services()[name]["image"]

    assert re.fullmatch(rf"ghcr\.io/dawoodikram482/pitwall-{name}:\d+\.\d+\.\d+", image), image
    assert "build" not in services()[name], "the VM pulls; only compose.dev.yaml builds"


def test_the_dev_override_builds_every_service_from_the_clones_next_to_the_hub() -> None:
    dev = load(DEPLOY / "compose.dev.yaml")["services"]

    for name in OURS:
        assert dev[name]["build"] == f"../../pitwall-{name}"
        assert dev[name]["image"] == f"pitwall-{name}:local", "never overwrite a pulled tag"


def test_only_ingest_has_the_owner_login_and_the_readers_use_pitwall_reader() -> None:
    for name, service in services().items():
        values = json.dumps(service.get("environment", {}))
        if name not in ("db", "ingest"):
            assert "POSTGRES_PASSWORD" not in values, f"{name} must not get the owner password"
    assert env("ingest")["DATABASE_URL"].startswith("postgresql+psycopg://pitwall:")
    for name in ("mcp", "sql"):
        assert env(name)["DATABASE_URL"].startswith("postgresql+psycopg://pitwall_reader:")
        assert "@db:5432/pitwall" in env(name)["DATABASE_URL"]


def test_each_secret_goes_only_to_the_services_that_use_it() -> None:
    holders = {
        "GROQ_API_KEY": {"agent", "sql"},
        "GEMINI_API_KEY": {"agent"},
        "LANGFUSE_SECRET_KEY": {"agent"},  # ingest crashes with Langfuse keys and no extra
        "PITWALL_HF_TOKEN": {"llm"},
        "INGEST_API_TOKEN": {"ingest", "ui", "n8n"},
        "ASK_API_TOKEN": {"mcp", "sql"},
        "NEON_OWNER_URL": set(),  # only the nightly job on the host reads it
    }
    for secret, allowed in holders.items():
        have = {n for n, s in services().items() if secret in json.dumps(s.get("environment", {}))}
        assert have == allowed, f"{secret} reaches {sorted(have)}"
    assert "env_file" not in json.dumps(services()), "one .env, passed explicitly"


def test_missing_secrets_stop_compose_with_a_message() -> None:
    text = (DEPLOY / "compose.yaml").read_text(encoding="utf-8")

    for name in ("POSTGRES_PASSWORD", "PITWALL_READER_PASSWORD", "INGEST_API_TOKEN", "ASK_API_TOKEN"):
        assert f"${{{name}:?set {name} in .env}}" in text


def test_every_setting_compose_reads_is_in_env_example() -> None:
    used = set(re.findall(r"\$\{([A-Z0-9_]+)", (DEPLOY / "compose.yaml").read_text(encoding="utf-8")))
    example = (DEPLOY / ".env.example").read_text(encoding="utf-8")
    listed = set(re.findall(r"^#?\s*([A-Z0-9_]+)=", example, re.M))

    assert used <= listed, f"not in .env.example: {sorted(used - listed)}"
    for job in ("NEON_OWNER_URL", "HC_DEPLOY_URL", "HC_BACKUP_URL", "HC_NEON_URL"):
        assert job in listed


def test_the_model_server_is_cached_and_gets_nothing_but_the_hf_token() -> None:
    llm = services()["llm"]
    command = llm["command"]

    assert command[command.index("-hf") + 1].endswith(":Q4_K_M")
    assert command[command.index("-np") + 1] == "1", "one slot keeps the schema in the prompt cache"
    assert set(llm["environment"]) == {"HF_TOKEN", "LLAMA_CACHE"}
    assert "llm-models:/models" in llm["volumes"]


def test_the_database_creates_the_reader_on_first_start() -> None:
    db = services()["db"]
    script = DEPLOY / "postgres" / "init" / "10-reader.sh"

    assert "./postgres/init:/docker-entrypoint-initdb.d:ro" in db["volumes"]
    assert "PITWALL_READER_PASSWORD" in db["environment"]
    text = script.read_text(encoding="utf-8")
    assert "default_transaction_read_only = on" in text
    assert "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO pitwall_reader" in text


# --- n8n --------------------------------------------------------------------------------


def workflow(name: str) -> dict[str, Any]:
    data: dict[str, Any] = json.loads((WORKFLOWS / name).read_text(encoding="utf-8"))
    return data


FLOWS = sorted(p.name for p in WORKFLOWS.glob("*.json"))


@pytest.mark.parametrize("name", FLOWS)
def test_every_connection_points_at_a_node(name: str) -> None:
    flow = workflow(name)
    names = {node["name"] for node in flow["nodes"]}

    assert len(names) == len(flow["nodes"])
    for source, outputs in flow["connections"].items():
        assert source in names
        for branch in outputs["main"]:
            assert {target["node"] for target in branch} <= names


def test_n8n_imports_and_publishes_every_workflow_before_it_starts() -> None:
    n8n = services()["n8n"]
    command = " ".join(n8n["command"])

    assert "n8n-setup" not in services(), "importing into a running n8n leaves new webhooks at 404"
    assert command.startswith("n8n import:workflow --separate --input=/workflows &&")
    for name in FLOWS:
        assert f"n8n publish:workflow --id={workflow(name)['id']} &&" in command
    assert command.endswith("exec n8n start")
    assert "./n8n/workflows:/workflows:ro" in n8n["volumes"]


def test_every_setting_the_workflows_read_is_passed_to_n8n() -> None:
    used = set()
    for name in FLOWS:
        used |= set(re.findall(r"\$env\.([A-Z_]+)", (WORKFLOWS / name).read_text(encoding="utf-8")))

    assert used == {"INGEST_URL", "INGEST_API_TOKEN", "ALERT_URL", "DEBRIEF_URL", "AGENT_URL"}
    assert used <= set(env("n8n"))
    assert env("n8n")["N8N_BLOCK_ENV_ACCESS_IN_NODE"] == "false"


def test_the_debrief_command_in_ingest_reaches_n8n_inside_the_network() -> None:
    assert env("ingest")["DEBRIEF_WEBHOOK_URL"] == "http://n8n:5678/webhook/pitwall-debrief"


# --- The VM: systemd units, scripts, cloud-init ------------------------------------------


def unit(name: str) -> str:
    return (DEPLOY / "systemd" / name).read_text(encoding="utf-8")


@pytest.mark.parametrize("job", ["deploy", "backup", "neon-sync"])
def test_each_job_has_a_timer_and_runs_an_executable_script(job: str) -> None:
    exec_start = re.search(r"^ExecStart=(.+)$", unit(f"pitwall-{job}.service"), re.M)

    assert exec_start
    # Run through bash: a Windows checkout can push the scripts without the executable bit.
    assert exec_start[1] == f"/bin/bash /opt/agent-avenger/deploy/bin/{job}.sh"
    assert (DEPLOY / "bin" / f"{job}.sh").exists()
    assert "[Install]" in unit(f"pitwall-{job}.timer")
    assert f"pitwall-{job}.timer" in (DEPLOY / "bin" / "install.sh").read_text(encoding="utf-8")


def test_the_nightly_jobs_run_after_each_other_and_catch_up_after_downtime() -> None:
    backup, sync = unit("pitwall-backup.timer"), unit("pitwall-neon-sync.timer")

    assert "OnCalendar=*-*-* 02:30:00 UTC" in backup
    assert "OnCalendar=*-*-* 03:15:00 UTC" in sync
    assert "Persistent=true" in backup
    assert "Persistent=true" in sync
    assert "OnUnitInactiveSec=5min" in unit("pitwall-deploy.timer")


def test_no_script_puts_a_secret_on_a_command_line() -> None:
    for script in (DEPLOY / "bin").glob("*.sh"):
        text = script.read_text(encoding="utf-8")
        assert '"$NEON_OWNER_URL"' not in text, script.name
        assert "-e NEON_URL=" not in text, script.name
        assert "-e PGPASSWORD=" not in text, script.name


def test_cloud_init_uses_exactly_what_terraform_passes() -> None:
    template = (ROOT / "infra" / "oci" / "cloud-init.yaml").read_text(encoding="utf-8")
    vm = (ROOT / "infra" / "oci" / "vm.tf").read_text(encoding="utf-8")
    passed = set(re.findall(r"^\s+(\w+)\s+=", vm.split("templatefile(")[1].split("}))")[0], re.M))

    assert set(re.findall(r"\$\{(\w+)\}", template)) == passed
    rendered = re.sub(r"\$\{\w+\}", "x", template)
    config = yaml.safe_load(rendered)
    assert template.startswith("#cloud-config")
    assert config["runcmd"][-1] == "bash /opt/agent-avenger/deploy/bin/install.sh"
    infra_env = next(f for f in config["write_files"] if f["path"] == "/etc/pitwall/infra.env")
    assert infra_env["permissions"] == "0600"


def test_the_oci_network_lets_nothing_in() -> None:
    network = (ROOT / "infra" / "oci" / "network.tf").read_text(encoding="utf-8")

    assert "ingress_security_rules {" not in network
    assert "egress_security_rules" in network


def test_the_neon_copy_waits_for_the_one_time_move_and_never_copies_an_empty_database() -> None:
    sync = (DEPLOY / "bin" / "neon-sync.sh").read_text(encoding="utf-8")
    restore = (DEPLOY / "bin" / "restore-from-neon.sh").read_text(encoding="utf-8")

    assert '[ ! -f "$STATE_DIR/neon-sync-on" ]' in sync
    assert "SELECT count(*) FROM laps" in sync
    assert sync.index("neon-sync-on") < sync.index("docker run"), "check before copying"
    assert 'touch "$STATE_DIR/neon-sync-on"' in restore
    assert restore.index("pg_restore") < restore.index("touch"), "turned on only after the move"


# --- Tools: compose itself and shellcheck (run by `poe check` and CI) ---------------------

REQUIRED = (
    "POSTGRES_PASSWORD",
    "PITWALL_READER_PASSWORD",
    "INGEST_API_TOKEN",
    "ASK_API_TOKEN",
    "PITWALL_GGUF_REPO",
)


def _docker_compose() -> bool:
    if shutil.which("docker") is None:
        return False
    return subprocess.run(["docker", "compose", "version"], capture_output=True, check=False).returncode == 0


@pytest.mark.skipif(not _docker_compose(), reason="docker compose is not installed")
@pytest.mark.parametrize("files", [["compose.yaml"], ["compose.yaml", "compose.dev.yaml"]], ids=["vm", "pc"])
def test_docker_compose_accepts_the_stack(files: list[str], tmp_path: Path) -> None:
    example = (DEPLOY / ".env.example").read_text(encoding="utf-8")
    filled = re.sub(rf"^({'|'.join(REQUIRED)})=$", r"\1=test", example, flags=re.M)
    (tmp_path / "test.env").write_text(filled, encoding="utf-8")
    args = [a for f in files for a in ("-f", str(DEPLOY / f))]

    result = subprocess.run(
        ["docker", "compose", "--env-file", str(tmp_path / "test.env"), *args, "config", "--quiet"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr


def test_the_shell_scripts_pass_shellcheck(tmp_path: Path) -> None:
    # On a copy with LF line endings, so a Windows checkout checks the same files the VM runs.
    shellcheck = shutil.which("shellcheck")
    assert shellcheck, "shellcheck comes with the dev dependencies: uv sync"
    scripts = [*sorted((DEPLOY / "bin").glob("*.sh")), *sorted((DEPLOY / "postgres" / "init").glob("*.sh"))]
    for script in scripts:
        copy = tmp_path / script.relative_to(ROOT)
        copy.parent.mkdir(parents=True, exist_ok=True)
        copy.write_bytes(script.read_bytes().replace(b"\r\n", b"\n"))
    shutil.copy(ROOT / ".shellcheckrc", tmp_path / ".shellcheckrc")

    result = subprocess.run(
        [shellcheck, *(str(tmp_path / s.relative_to(ROOT)) for s in scripts)],
        capture_output=True,
        text=True,
        check=False,
        cwd=tmp_path,
    )
    assert result.returncode == 0, result.stdout


def test_no_script_relies_on_the_executable_bit() -> None:
    deploy = (DEPLOY / "bin" / "deploy.sh").read_text(encoding="utf-8")
    readme = (DEPLOY / "README.md").read_text(encoding="utf-8")

    assert 'bash "$DEPLOY_DIR/bin/install.sh" --units' in deploy
    assert not re.search(r"sudo (/opt/agent-avenger/deploy/)?bin/", readme), "run the scripts with bash"


def test_the_reader_script_is_safe_to_source_into_the_postgres_entrypoint() -> None:
    lines = (DEPLOY / "postgres" / "init" / "10-reader.sh").read_text(encoding="utf-8").splitlines()

    assert not [line for line in lines if re.match(r"\s*(set|exit)\b", line)]
    assert any("ON_ERROR_STOP=1" in line for line in lines)


def test_the_neon_scripts_accept_the_sqlalchemy_form_of_the_url_too() -> None:
    for name in ("neon-sync.sh", "restore-from-neon.sh"):
        text = (DEPLOY / "bin" / name).read_text(encoding="utf-8")
        assert 'NEON_URL="${NEON_URL/postgresql+psycopg:/postgresql:}"' in text, name


def test_tailscale_serve_cannot_hang_the_first_boot() -> None:
    install = (DEPLOY / "bin" / "install.sh").read_text(encoding="utf-8")
    serves = [
        line
        for line in install.splitlines()
        if "tailscale serve" in line and not line.lstrip().startswith("#")
    ]

    assert len(serves) == 3
    for line in serves:
        assert "timeout 30 tailscale serve --bg" in line
