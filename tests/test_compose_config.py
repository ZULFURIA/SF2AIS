from pathlib import Path
import re


def test_compose_rebuilds_image_from_current_checkout():
    compose_path = Path(__file__).resolve().parents[1] / "docker-compose.yml"
    compose = compose_path.read_text(encoding="utf-8")
    assert re.search(r"(?m)^    pull_policy:\s*build\s*$", compose), (
        "Docker Compose must rebuild sf2ais from the current checkout instead of reusing a stale image tag."
    )
