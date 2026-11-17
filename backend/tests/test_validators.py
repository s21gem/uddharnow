import pytest

from core import security
from core.constants import CATEGORIES
from core.exceptions import ValidationError
from core.geo import cells_around, grid_cell, haversine_m
from core.validators import (
    clean_text,
    parse_float,
    parse_int,
    validate_choice,
    validate_contact,
    validate_coords,
    validate_password,
)


def test_clean_text_trims_and_collapses_spaces():
    assert clean_text("  fire   near  bazar ", "d") == "fire near bazar"


@pytest.mark.parametrize("value", ["", "   ", None, 42])
def test_clean_text_rejects_empty_or_non_text(value):
    with pytest.raises(ValidationError):
        clean_text(value, "description")


def test_clean_text_length_limits():
    with pytest.raises(ValidationError, match="at least 10"):
        clean_text("short", "description", 10, 500)
    with pytest.raises(ValidationError, match="at most 5"):
        clean_text("too long text", "name", 1, 5)


def test_validate_choice_ignores_case():
    assert validate_choice(" fire ", CATEGORIES, "category") == "FIRE"
    with pytest.raises(ValidationError, match="not valid"):
        validate_choice("volcano", CATEGORIES, "category")


@pytest.mark.parametrize("value", ["abc", None, True, "nan", "inf"])
def test_parse_float_rejects_bad_numbers(value):
    with pytest.raises(ValidationError):
        parse_float(value, "x")


def test_parse_int_bounds():
    assert parse_int(" 7 ", "n", 1, 10) == 7
    with pytest.raises(ValidationError):
        parse_int("0", "n", 1, 10)
    with pytest.raises(ValidationError):
        parse_int("3.5", "n")


def test_coords_inside_dhaka_are_rounded():
    assert validate_coords("23.75091234", 90.3935) == (23.750912, 90.3935)


@pytest.mark.parametrize("lat,lng", [(22.3569, 91.7832), (95, 90.4), (23.75, "east")])
def test_coords_outside_dhaka_or_invalid(lat, lng):
    with pytest.raises(ValidationError):
        validate_coords(lat, lng)


@pytest.mark.parametrize("raw,expected", [
    ("01711000001", "01711000001"),
    ("+8801711000001", "01711000001"),
    ("017-1100-0001", "01711000001"),
    ("Farhana@Example.com", "farhana@example.com"),
])
def test_contact_normalised(raw, expected):
    assert validate_contact(raw) == expected


@pytest.mark.parametrize("raw", ["01211000001", "12345", "not an email"])
def test_contact_rejected(raw):
    with pytest.raises(ValidationError):
        validate_contact(raw)


def test_password_rules():
    assert validate_password("citizen123") == "citizen123"
    for bad in ("short1", "lettersonly", "12345678"):
        with pytest.raises(ValidationError):
            validate_password(bad)


def test_password_hash_and_verify():
    salt, digest = security.hash_password("citizen123")
    assert security.verify_password("citizen123", salt, digest)
    assert not security.verify_password("wrong123", salt, digest)
    assert security.hash_password("citizen123")[1] != digest     # new salt each time


def test_haversine_known_distance():
    # Karwan Bazar to Shahbag is roughly 1.4 km.
    assert 1200 < haversine_m(23.7509, 90.3935, 23.7383, 90.3958) < 1600


def test_cells_around_include_own_cell():
    cells = cells_around(23.7509, 90.3935, 500)
    assert grid_cell(23.7509, 90.3935) in cells
    assert len(cells) == len(set(cells))
