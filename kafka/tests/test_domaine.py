from datetime import date, datetime, timezone

import pytest

from flux.domaine import Detection, DetectionInvalide
from tests.doublures import detection


def test_champs_firms_texte_ou_nombres():
    d = Detection.depuis_champs({"latitude": "35.1", "longitude": "-6.05", "acq_date": "2022-07-14",
                                 "acq_time": "0049", "satellite": "N", "confidence": "n", "frp": "",
                                 "daynight": "N"})
    assert d.acq_time == 49
    assert d.frp is None
    assert d.instant == datetime(2022, 7, 14, 0, 49, tzinfo=timezone.utc)


def test_cle_identique_a_la_contrainte_unique_sql():
    d = detection()
    assert d.cle == (date(2022, 7, 14), 1326, "N", 35.10, -6.05)


def test_aller_retour_des_champs():
    d = detection(acq_time=7)
    assert Detection.depuis_champs(d.vers_champs()) == d
    assert d.vers_champs()["acq_time"] == "0007"


@pytest.mark.parametrize("champs", [
    {"latitude": "95", "longitude": "0", "acq_date": "2022-07-14", "acq_time": "1200", "satellite": "N"},
    {"latitude": "35", "longitude": "-6", "acq_date": "2022-07-14", "acq_time": "2460", "satellite": "N"},
    {"latitude": "35", "longitude": "-6", "acq_date": "14/07/2022", "acq_time": "1200", "satellite": "N"},
    {"latitude": "35", "longitude": "-6", "acq_date": "2022-07-14", "acq_time": "1200", "satellite": ""},
    {"longitude": "-6", "acq_date": "2022-07-14", "acq_time": "1200", "satellite": "N"},
])
def test_champs_invalides(champs):
    with pytest.raises(DetectionInvalide):
        Detection.depuis_champs(champs)
