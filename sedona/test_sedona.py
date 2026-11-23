"""Contrôle 6 de It0 : Spark démarre avec Sedona et calcule une géométrie.

Lancé par scripts/verifier.sh (docker compose exec sedona python3 ...) ou depuis JupyterLab
(notebook 00_test_sedona.ipynb) : une seule version du test.
"""
from sedona.spark import SedonaContext


def main() -> None:
    sedona = SedonaContext.create(SedonaContext.builder().appName("feuxsig-test").getOrCreate())
    sedona.sql("SELECT ST_AsText(ST_Point(1.0, 2.0)) AS p").show()
    sedona.stop()


if __name__ == "__main__":
    main()
