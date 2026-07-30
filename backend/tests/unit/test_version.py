import tomllib
from pathlib import Path

from app.version import APP_VERSION

BACKEND_ROOT = Path(__file__).resolve().parents[2]


def test_application_version_is_non_empty_and_matches_pyproject() -> None:
    pyproject = tomllib.loads(
        (BACKEND_ROOT / "pyproject.toml").read_text(encoding="utf-8")
    )

    assert APP_VERSION
    assert pyproject["project"]["version"] == APP_VERSION
