include ./Makefile.os
include ./Makefile.docker
include ./Makefile.maven

RELEASE_VERSION ?= latest
VERSION ?= `cat clients.version`
PROJECT_NAME = test-clients

DOCKER_TARGETS = docker_build docker_push docker_tag docker_load docker_save docker_delete_archive docker_amend_manifest docker_gha_sign_manifest docker_gha_sbom docker_gha_push_sbom

DEFAULT_IMAGE_FILE = builders/src/main/java/io/strimzi/testclients/configuration/Image.java
# The default image compiled into the builders always points at the GA release, so that the JARs
# published for the release candidates and for the GA release are identical. When testing a release
# candidate, use the STRIMZI_TEST_CLIENTS_DEFAULT_IMAGE environment variable to select the RC image.
DEFAULT_IMAGE_VERSION = $(shell echo $(RELEASE_VERSION) | $(SED) -E 's/-[rR][cC][0-9]+$$//')

release: release_examples release_maven release_clients_version release_default_image release_package

next_version:
	mvn versions:set -DnewVersion=$(shell echo $(NEXT_VERSION) | tr a-z A-Z)
	mvn versions:commit
	echo "$(NEXT_VERSION)\c" > clients.version

release_examples:
	echo "Changing images in examples to: $(RELEASE_VERSION)"
	$(FIND) ./examples -name '*.yaml' -type f -exec $(SED) -i '/image: "\?quay.io\/strimzi-test-clients\/[a-zA-Z0-9_.-]\?\+:[a-zA-Z0-9_.-]\+-kafka-[0-9.]\+"\?/s/:[a-zA-Z0-9_.-]\+-kafka-\([0-9.]\+\)/:$(RELEASE_VERSION)-kafka-\1/g' {} \;

release_maven:
	echo "Update pom versions to: $(RELEASE_VERSION)"
	mvn versions:set -DnewVersion=$(shell echo $(RELEASE_VERSION) | tr a-z A-Z)
	mvn versions:commit

release_clients_version:
	echo "$(RELEASE_VERSION)\c" > clients.version

release_default_image:
	echo "Changing the default image in builders to: $(DEFAULT_IMAGE_VERSION)"
	$(SED) -i 's|\(quay\.io/strimzi-test-clients/test-clients\):[a-zA-Z0-9_.-]\+-kafka-\([0-9.]\+\)|\1:$(DEFAULT_IMAGE_VERSION)-kafka-\2|g' $(DEFAULT_IMAGE_FILE)

# Verifies that the examples and the default image in the builders point at the version being
# released and not at a floating tag such as `latest`. Run it after `make release` and before
# publishing anything.
check_release_version:
	RELEASE_VERSION=$(RELEASE_VERSION) DEFAULT_IMAGE_VERSION=$(DEFAULT_IMAGE_VERSION) ./.github/scripts/check-release-version.sh

release_package:
	tar -z -cf ./strimzi-test-clients-$(RELEASE_VERSION).tar.gz ./examples
	zip -r ./strimzi-test-clients-$(RELEASE_VERSION).zip ./examples

clean: make java_clean

pushtocentral:
	./.github/scripts/push-to-central.sh