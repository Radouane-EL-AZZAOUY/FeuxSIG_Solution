import io
import json

import pytest

from flux.domaine import MessageDetection, MessageIllisible
from flux.infrastructure.codec_json import CodecJson
from flux.infrastructure.configuration import charger_configuration, lire_env
from flux.infrastructure.sources import SourceApiFirms, detections_csv
from tests.doublures import HorlogeSimulee, detection

CSV_FIRMS = (
    "latitude,longitude,bright_ti4,scan,track,acq_date,acq_time,satellite,instrument,confidence,version,"
    "bright_ti5,frp,daynight\n"
    "35.10,-6.05,330.1,0.4,0.4,2022-07-14,1326,N,VIIRS,n,2.0NRT,290.2,12.4,D\n"
    "91,-6.05,330.1,0.4,0.4,2022-07-14,1326,N,VIIRS,n,2.0NRT,290.2,12.4,D\n"
    "35.20,-6.10,331.0,0.4,0.4,2022-07-14,0049,N,VIIRS,h,2.0NRT,291.0,,N\n"
)


def test_format_du_message_t51():
    octets = CodecJson().encoder(MessageDetection(detection(), "rejeu", HorlogeSimulee().maintenant()))
    assert json.loads(octets) == {
        "latitude": 35.10, "longitude": -6.05, "acq_date": "2022-07-14", "acq_time": "1326",
        "satellite": "N", "instrument": "VIIRS", "confidence": "", "frp": "12.4", "daynight": "",
        "source": "rejeu", "produit_le": "2026-12-10T10:00:00Z"}


def test_aller_retour_du_codec():
    codec = CodecJson()
    m = MessageDetection(detection(), "api", HorlogeSimulee().maintenant())
    assert codec.decoder(codec.encoder(m)) == m


@pytest.mark.parametrize("octets", [b"", b"{", b'{"latitude": 35}', b"[1, 2]"])
def test_message_illisible(octets):
    with pytest.raises(MessageIllisible):
        CodecJson().decoder(octets)


def test_csv_firms_ligne_invalide_sautee():
    detections = list(detections_csv(io.StringIO(CSV_FIRMS)))
    assert [(d.latitude, d.acq_time, d.frp) for d in detections] == [(35.10, 1326, 12.4), (35.20, 49, None)]


class ReponseFactice:
    def __init__(self, texte: str) -> None:
        self.text = texte

    def raise_for_status(self) -> None:
        pass


class SessionFactice:
    def __init__(self, texte: str) -> None:
        self.texte = texte
        self.urls: list[str] = []

    def get(self, url: str, timeout: float) -> ReponseFactice:
        self.urls.append(url)
        return ReponseFactice(self.texte)


def test_api_firms_interroge_chaque_produit_sur_l_emprise():
    session = SessionFactice(CSV_FIRMS)
    source = SourceApiFirms("CLE", "-6.5,34.8,-5.6,35.4", session=session)
    assert len(list(source.lire())) == 4
    assert session.urls == [
        "https://firms.modaps.eosdis.nasa.gov/api/area/csv/CLE/VIIRS_SNPP_NRT/-6.5,34.8,-5.6,35.4/1",
        "https://firms.modaps.eosdis.nasa.gov/api/area/csv/CLE/VIIRS_NOAA20_NRT/-6.5,34.8,-5.6,35.4/1"]


def test_api_firms_reponse_d_erreur():
    with pytest.raises(RuntimeError, match="Invalid MAP_KEY"):
        list(SourceApiFirms("CLE", "0,0,1,1", session=SessionFactice("Invalid MAP_KEY.")).lire())


def test_api_firms_sans_cle():
    with pytest.raises(ValueError):
        SourceApiFirms("", "0,0,1,1")


def test_env_commentaires_guillemets_et_fins_de_ligne_windows(tmp_path):
    fichier = tmp_path / ".env"
    fichier.write_bytes(b'# commentaire\r\nPOSTGRES_PORT=5434\r\nMACHINE="AMD, 23 Go"\r\n\r\nVIDE=\r\n')
    assert lire_env(fichier) == {"POSTGRES_PORT": "5434", "MACHINE": "AMD, 23 Go", "VIDE": ""}


def test_configuration_env_puis_variables_d_environnement(tmp_path):
    fichier = tmp_path / ".env"
    fichier.write_text("POSTGRES_PORT=5434\nPOSTGRES_PASSWORD=a b@c\nKAFKA_TOPIC=t\n", encoding="utf-8")
    config = charger_configuration(fichier, {"KAFKA_TOPIC": "autre"})
    assert config.topic == "autre"
    assert config.dsn == "postgresql://feuxsig:a%20b%40c@localhost:5434/feuxsig"
    assert config.firms_map_key is None
