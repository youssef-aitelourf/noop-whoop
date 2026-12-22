from pathlib import Path

import pytest
from pyrage import x25519

from app import nightly
from scripts import restore_check
from tests.conftest import add_user


@pytest.fixture
def backup(settings, store) -> tuple[Path, x25519.Identity]:
    identity = x25519.Identity.generate()
    settings.backup_age_recipient = str(identity.to_public())
    add_user(store, "someone@example.com")
    return nightly.run(settings), identity


def key_file(tmp_path: Path, identity: x25519.Identity) -> Path:
    path = tmp_path / "age.key"
    path.write_text(f"# created: today\n# public key: {identity.to_public()}\n{identity}\n")
    return path


def test_a_backup_is_checked_without_showing_its_content(backup, tmp_path, capsys):
    path, identity = backup
    restore_check.main([str(path), "--identity", str(key_file(tmp_path, identity))])
    printed = capsys.readouterr().out
    assert "users=1" in printed and "entries=0" in printed
    assert "example.com" not in printed


def test_output_keeps_the_database_and_never_overwrites(backup, tmp_path):
    path, identity = backup
    output = tmp_path / "restored.db"
    arguments = [str(path), "--identity", str(key_file(tmp_path, identity)), "--output", str(output)]
    restore_check.main(arguments)
    assert output.stat().st_mode & 0o777 == 0o600
    assert restore_check.count_rows(output)["users"] == 1

    before = output.read_bytes()
    with pytest.raises(SystemExit) as stopped:
        restore_check.main(arguments)
    assert "existe déjà" in stopped.value.code
    assert output.read_bytes() == before


def test_a_wrong_key_restores_nothing(backup, tmp_path):
    path, _ = backup
    output = tmp_path / "restored.db"
    other = key_file(tmp_path, x25519.Identity.generate())
    with pytest.raises(SystemExit) as stopped:
        restore_check.main([str(path), "--identity", str(other), "--output", str(output)])
    assert "mauvaise clé" in stopped.value.code
    assert not output.exists()


@pytest.mark.parametrize("content", ["", "AGE-SECRET-KEY-1FAUX\n"])
def test_a_file_without_a_valid_key_is_refused(backup, tmp_path, content):
    path, _ = backup
    key = tmp_path / "age.key"
    key.write_text(content)
    with pytest.raises(SystemExit) as stopped:
        restore_check.main([str(path), "--identity", str(key)])
    assert "clé" in stopped.value.code
