# Opcjonalny plik lokalny. Tagi obrazów zawierają też numer przebudowy.
-include .env
RELEASE_TAG := $(shell git tag --sort=-v:refname --list '[0-9]*.[0-9]*.[0-9]*-b*' | head -1)
KEYCLOAK_VERSION ?= $(if $(RELEASE_TAG),$(firstword $(subst -b, ,$(RELEASE_TAG))),26.8.3)
IMAGE_NAME = lapierre/keycloak
IMAGE_VERSION ?= $(KEYCLOAK_VERSION)-SNAPSHOT
export KEYCLOAK_VERSION IMAGE_NAME IMAGE_VERSION

.PHONY: info build push github

info:
	@echo "Keycloak upstream : $$KEYCLOAK_VERSION"
	@echo "Image version     : $$IMAGE_VERSION"
	@echo "Image name        : $$IMAGE_NAME:$$IMAGE_VERSION"

build:
	bash .github/scripts/local-build.sh

# Lokalne obrazy mogą aktualizować tylko tag deweloperski.
push:
	docker push "$$IMAGE_NAME:dev"

# Wydania produkcyjne przechodzą przez te same testy i podpisy co harmonogram.
github:
	gh workflow run check-and-build.yaml --ref master -f "force_version=$$KEYCLOAK_VERSION"
