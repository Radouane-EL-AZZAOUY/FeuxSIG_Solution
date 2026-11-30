import json
from datetime import timedelta

import pytest

from flux.application import ConsommerDetections, PublierNouvellesDetections, RejouerDetections
from flux.domaine import MessageDetection
from flux.infrastructure.codec_json import CodecJson
from tests.doublures import (AbonnementMemoire, DepotMemoire, HorlogeSimulee, PublicateurMemoire,
                             SourceFixe, detection)

codec = CodecJson()


# --- Publier (mode api)

def test_un_cycle_publie_chaque_detection_une_fois_avec_la_date_pour_cle():
    source = SourceFixe([detection(1300), detection(1400)])
    publicateur = PublicateurMemoire()
    publiees = PublierNouvellesDetections(source, publicateur, HorlogeSimulee()).executer()
    assert publiees == 2
    assert [m.cle_partition for m in publicateur.messages] == ["2022-07-14", "2022-07-14"]
    assert publicateur.vidages == 1


def test_les_cycles_suivants_ne_republient_pas_les_points_deja_envoyes():
    aujourd_hui = HorlogeSimulee().maintenant().date().isoformat()  # l'API renvoie les dernières 24 h
    a, b, c = (detection(t, jour=aujourd_hui) for t in (1300, 1400, 1500))
    source = SourceFixe([a, b], [a, b, c])
    publicateur = PublicateurMemoire()
    cas = PublierNouvellesDetections(source, publicateur, HorlogeSimulee())
    assert (cas.executer(), cas.executer()) == (2, 1)
    assert publicateur.messages[-1].detection == c


def test_la_memoire_oublie_les_detections_sorties_de_la_fenetre_de_l_api():
    ancienne = detection(jour="2026-12-01")
    horloge = HorlogeSimulee()  # 10 décembre : le 1er est hors de la fenêtre d'un jour (+ marge)
    publicateur = PublicateurMemoire()
    cas = PublierNouvellesDetections(SourceFixe([ancienne]), publicateur, horloge)
    cas.executer()
    cas.executer()
    assert len(publicateur.messages) == 2  # oubliée, donc republiée : sans effet grâce au dépôt idempotent


def test_tourner_attend_la_periode_entre_deux_cycles():
    horloge = HorlogeSimulee()
    PublierNouvellesDetections(SourceFixe([]), PublicateurMemoire(), horloge).tourner(900, cycles=3)
    assert horloge.attentes == [900, 900]


# --- Rejouer

def test_le_rejeu_respecte_l_ordre_et_les_ecarts_acceleres():
    source = SourceFixe([detection(1400), detection(1300), detection(1300, lat=35.2)])
    publicateur = PublicateurMemoire()
    horloge = HorlogeSimulee()
    assert RejouerDetections(source, publicateur, horloge, acceleration=360).executer() == 3
    assert [m.detection.acq_time for m in publicateur.messages] == [1300, 1300, 1400]
    assert horloge.attentes == [10.0]  # 1 heure / 360 = 10 s ; aucun délai entre deux points simultanés
    assert all(m.source == "rejeu" for m in publicateur.messages)
    assert publicateur.messages[-1].produit_le - publicateur.messages[0].produit_le == timedelta(seconds=10)


def test_acceleration_nulle_refusee():
    with pytest.raises(ValueError):
        RejouerDetections(SourceFixe([]), PublicateurMemoire(), HorlogeSimulee(), acceleration=0)


# --- Consommer

def message(d=None) -> bytes:
    return codec.encoder(MessageDetection(d or detection(), "rejeu", HorlogeSimulee().maintenant()))


def test_chaque_message_est_enregistre_puis_valide():
    abonnement = AbonnementMemoire([message(detection(1300)), message(detection(1400))])
    bilan = ConsommerDetections(abonnement, codec, DepotMemoire(alertes_par_detection=2)).executer()
    assert (bilan.recus, bilan.enregistres, bilan.alertes, bilan.rejetes) == (2, 2, 4, 0)
    assert len(abonnement.valides) == 2


def test_relire_les_memes_messages_ne_cree_aucune_alerte_de_plus():
    depot = DepotMemoire()
    lot = [message(detection(1300)), message(detection(1400))]
    ConsommerDetections(AbonnementMemoire(lot), codec, depot).executer()
    bilan = ConsommerDetections(AbonnementMemoire(lot), codec, depot).executer()  # redémarrage, relecture
    assert bilan.alertes == 0 and bilan.enregistres == 2


def test_un_message_illisible_ou_refuse_est_ecarte_sans_bloquer_le_topic():
    refuse = message(detection(jour="2030-01-01"))
    abonnement = AbonnementMemoire([b"pas du json", json.dumps({"latitude": 1}).encode(), refuse, message()])
    bilan = ConsommerDetections(abonnement, codec, DepotMemoire(refuser_apres="2027-12-31")).executer()
    assert (bilan.rejetes, bilan.enregistres) == (3, 1)
    assert len(abonnement.valides) == 4


def test_une_panne_de_la_base_remonte_sans_valider_l_offset():
    abonnement = AbonnementMemoire([message()])
    with pytest.raises(ConnectionError):
        ConsommerDetections(abonnement, codec, DepotMemoire(panne=ConnectionError("base injoignable"))).executer()
    assert abonnement.valides == []


def test_max_messages_arrete_le_consommateur():
    abonnement = AbonnementMemoire([message(detection(t)) for t in (1300, 1400, 1500)])
    assert ConsommerDetections(abonnement, codec, DepotMemoire()).executer(max_messages=2).recus == 2
