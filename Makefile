# =============================================================================
# Makefile for slit scan (wraps CMake + Ninja, README export, AUR, Flatpak)
# =============================================================================
# Run `make help` for the full list. Common ones:
#   make                  # Release build in build/ (build-<distro> in a VM)
#   make run ARGS="..."   # Build and run (e.g. ARGS=--no-splash)
#   make readme           # Export README.org -> .github/README.md
#   make release          # Check, tag, push tag, publish slit-scan to the AUR
#   make flatpak-deps     # One-time: flatpak-builder, Flathub remote, runtime
#   make flatpak flatpak-run   # Build, install and run the Flatpak
#   make aur-publish-git  # Publish slit-scan-git to the AUR
#   make aur-publish-bin  # Upload prebuilt tarball, publish slit-scan-bin
#   make clean / distclean
#
# The master PKGBUILDs live in packaging/aur/<pkg>/; the AUR clones in
# $(AUR_ROOT)/<pkg>/ are only ever written by this Makefile.
# =============================================================================

PKG_NAME      ?= slit-scan
PKG_GIT       ?= slit-scan-git
PKG_BIN       ?= slit-scan-bin
EXE_NAME      ?= slitscan
APP_ID        ?= de.atomlogik.SlitScan

# Build directories. On the host they are build/ and build-debug/. In a
# virtual machine sharing this source tree (systemd-detect-virt says so)
# each distro gets its own, named from /etc/os-release, e.g.
# build-ubuntu-24.04 and build-debug-ubuntu-24.04, so the builds of
# different distros never share a CMake cache. Override with
# DISTRO=<name>, or DISTRO= for plain build/.
IN_VM         := $(shell systemd-detect-virt --vm --quiet 2>/dev/null && echo yes)
OS_NAME       := $(shell . /etc/os-release 2>/dev/null && echo "$${ID}$${VERSION_ID:+-$$VERSION_ID}")
DISTRO        ?= $(if $(IN_VM),$(OS_NAME),)
BUILD_SUFFIX  := $(if $(DISTRO),-$(DISTRO),)
BUILD_DIR     := build$(BUILD_SUFFIX)
DEBUG_DIR     := build-debug$(BUILD_SUFFIX)
FLATPAK_DIR   := build-flatpak
PREFIX        ?= $(HOME)/.local
JOBS          ?= $(shell nproc)
ARGS          ?=

# KEEP=1 leaves .flatpak-builder/build/<module>-N in place after a failure,
# so the module's meson/CMake logs can be read.
KEEP          ?=

GITHUB_REMOTE ?= github
BOOKMARK      ?= master
AUR_ROOT      ?= /development/aur
PKGREL        ?= 1
# slit-scan-bin's own pkgrel: bump it alone (BIN_PKGREL=2) to republish
# after an Arch soname bump (OpenCV etc.) without a new upstream release.
BIN_PKGREL    ?= $(PKGREL)
BIN_ARCH      ?= x86_64
# owner/repo on GitHub, for gh, taken from the $(GITHUB_REMOTE) remote
# (gh would otherwise pick the default remote, which is the local repo).
GITHUB_REPO   ?= $(shell git remote get-url $(GITHUB_REMOTE) 2>/dev/null | \
                   sed -E 's#^(git@github\.com:|ssh://git@github\.com/|https://github\.com/)##; s#\.git$$##')

EMACS         ?= emacs
README_ORG    := README.org
README_MD     := .github/README.md
README_EL     := tools/export-readme.el

FLATPAK_YML   := packaging/flatpak/$(APP_ID).yml
FLATPAK_REPO  := build-flatpak-repo
# The module in the manifest that builds our own code; see flatpak-shell.
FLATPAK_MODULE ?= $(PKG_NAME)
FLATPAK_KEEP  := $(if $(KEEP),--keep-build-dirs,)
# Flathub's build service mirrors screenshots here and commits them as a
# screenshots/<arch> ref; flatpak-repo does the same so the repo lint agrees.
FLATPAK_MEDIA := https://dl.flathub.org/media
FLATPAK_ARCH  ?= $(shell flatpak --default-arch)
# The runtime the manifest asks for, so flatpak-deps installs that one.
FLATPAK_RUNTIME := $(shell sed -nE "s/^runtime-version: *'?([^']+)'?.*/\1/p" $(FLATPAK_YML))

# For FLATHUB_DIR, set this to what your local setup or environment is.
# You can do this from an environment variable.
FLATHUB_DIR   ?= /development/flathub
FLATHUB_YML   := $(FLATHUB_DIR)/$(notdir $(FLATPAK_YML))

AUR_SRC       := packaging/aur/$(PKG_NAME)
AUR_SRC_GIT   := packaging/aur/$(PKG_GIT)
AUR_DEST      := $(AUR_ROOT)/$(PKG_NAME)
AUR_DEST_GIT  := $(AUR_ROOT)/$(PKG_GIT)
AUR_SRC_BIN   := packaging/aur/$(PKG_BIN)
AUR_DEST_BIN  := $(AUR_ROOT)/$(PKG_BIN)

# Version from project(... VERSION x.y.z) in CMakeLists.txt
VERSION := $(shell sed -nE 's/.*project\([^)]*VERSION[[:space:]]+([0-9]+(\.[0-9]+)*).*/\1/p' CMakeLists.txt | head -n1)
TAG     := v$(VERSION)
TARBALL := dist/$(PKG_NAME)-$(VERSION).tar.gz
BUNDLE  := dist/$(PKG_NAME)-$(VERSION).flatpak
# Prebuilt tree for slit-scan-bin, uploaded as a GitHub release asset.
# pkgrel is in the name so a soname rebuild never replaces an asset an
# older PKGBUILD's checksum points at.
BIN_TARBALL_NAME := $(PKG_NAME)-$(VERSION)-$(BIN_PKGREL)-$(BIN_ARCH).tar.zst
BIN_TARBALL      := dist/$(BIN_TARBALL_NAME)
BIN_WORK         := dist/bin-build

CMAKE_COMMON := -G Ninja -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
# In a VM, build as the packages do: the committed UI files as they
# are, rather than regenerate them into the host's shared source tree
# (and need Cambalache there), and no playground programs.
ifneq ($(IN_VM),)
CMAKE_COMMON += -DSLITSCAN_REGENERATE_UI=OFF -DENABLE_PLAYGROUND=OFF
endif

.DEFAULT_GOAL := build
.PHONY: help version build-dir deps need-hekate configure build debug run run-debug install uninstall \
        readme readme-check dist tag tag-push \
        flatpak-deps flatpak-build flatpak flatpak-run flatpak-shell \
        flatpak-repo flatpak-lint flatpak-lint-repo flatpak-bundle \
        flatpak-uninstall flathub-sync \
        aur-prepare aur-check aur-test aur-publish \
        aur-prepare-git aur-publish-git aur-prepare-bin aur-publish-bin release \
        clean clean-flatpak clean-aur distclean

# ---------------------------------------------------------------- info -------

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

version: ## Print the version from CMakeLists.txt
	@echo $(VERSION)

build-dir: ## Print the build directories used on this machine
	@echo "$(BUILD_DIR) $(DEBUG_DIR)$(if $(IN_VM),  (VM: $(OS_NAME)),)"

deps: ## Install build dependencies (Arch, via aura), hekate from the AUR
	aura -S --needed clang cmake ninja gtkmm-4.0 opencv yaml-cpp libzip ffmpeg
	pacman -Qq hekate >/dev/null 2>&1 || aura -A hekate

# makepkg -s installs repo packages only; hekate is in the AUR.
need-hekate:
	@pacman -Qq hekate >/dev/null 2>&1 || \
	  { echo "hekate is not installed; run 'aura -A hekate' (or 'make deps')."; exit 1; }

# --------------------------------------------------------------- build -------

$(BUILD_DIR)/build.ninja:
	cmake -S . -B $(BUILD_DIR) $(CMAKE_COMMON) \
	      -DCMAKE_BUILD_TYPE=Release \
	      -DCMAKE_INSTALL_PREFIX=$(PREFIX)

$(DEBUG_DIR)/build.ninja:
	cmake -S . -B $(DEBUG_DIR) $(CMAKE_COMMON) -DCMAKE_BUILD_TYPE=Debug

configure: ## Re-run CMake configure for the release build
	cmake -S . -B $(BUILD_DIR) $(CMAKE_COMMON) \
	      -DCMAKE_BUILD_TYPE=Release \
	      -DCMAKE_INSTALL_PREFIX=$(PREFIX)

build: $(BUILD_DIR)/build.ninja ## Release build in build/ (build-<distro> in a VM)
	cmake --build $(BUILD_DIR) -j $(JOBS)

debug: $(DEBUG_DIR)/build.ninja ## Debug build in build-debug/ (build-debug-<distro> in a VM)
	cmake --build $(DEBUG_DIR) -j $(JOBS)

run: build ## Build and run (ARGS="--no-splash")
	./$(BUILD_DIR)/main/$(EXE_NAME) $(ARGS)

run-debug: debug ## Debug build and run
	./$(DEBUG_DIR)/main/$(EXE_NAME) $(ARGS)

install: build ## Install to PREFIX (default ~/.local)
	cmake --install $(BUILD_DIR) --prefix $(PREFIX)

uninstall: ## Remove what install put in place
	@test -f $(BUILD_DIR)/install_manifest.txt || \
	  { echo "No install manifest; run 'make install' first."; exit 1; }
	xargs rm -vf < $(BUILD_DIR)/install_manifest.txt

# -------------------------------------------------------------- README -------

$(README_MD): $(README_ORG) $(README_EL)
	$(EMACS) --batch -l $(README_EL)

readme: $(README_MD) ## Export README.org to .github/README.md

readme-check: ## Fail if .github/README.md is older than README.org
	@test $(README_MD) -nt $(README_ORG) || \
	  { echo "$(README_MD) is out of date; run 'make readme'."; exit 1; }

# ------------------------------------------------------------- release -------

# git archive leaves submodules out, so hekate is archived on its
# own, at the commit HEAD records for it, and the two are joined.
HEKATE_DIR    := third_party/hekate
HEKATE_COMMIT  = $(shell git rev-parse HEAD:$(HEKATE_DIR))

dist: ## Source tarball of the last commit (git HEAD = jj @-), hekate included
	@mkdir -p dist
	git archive --format=tar --prefix=$(PKG_NAME)-$(VERSION)/ -o dist/main.tar HEAD
	git -C $(HEKATE_DIR) archive --format=tar \
	  --prefix=$(PKG_NAME)-$(VERSION)/$(HEKATE_DIR)/ -o $(CURDIR)/dist/hekate.tar $(HEKATE_COMMIT)
	tar --concatenate -f dist/main.tar dist/hekate.tar
	gzip -9n < dist/main.tar > $(TARBALL)
	rm -f dist/main.tar dist/hekate.tar
	@echo "Created $(TARBALL)"

tag: ## Tag the last commit as v<version>
	@git rev-parse -q --verify refs/tags/$(TAG) >/dev/null && \
	  { echo "Tag $(TAG) already exists; bump VERSION in CMakeLists.txt."; exit 1; } || true
	git tag -a $(TAG) -m "Release $(VERSION)"
	@echo "Tagged $(TAG) on $$(git rev-parse --short HEAD)"

tag-push: ## Push the tag to GitHub
	git push $(GITHUB_REMOTE) $(TAG)

# ------------------------------------------------------------- Flatpak -------
# flatpak-builder caches each module in .flatpak-builder/, which --force-clean
# does NOT remove: it only empties $(FLATPAK_DIR), which flatpak-builder
# insists on. So every target here is incremental -- editing our own code
# rebuilds only the $(FLATPAK_MODULE) module.

flatpak-deps: ## One-time: flatpak-builder, Flathub remote, runtime and SDK
	aura -S --needed flatpak flatpak-builder
	flatpak remote-add --user --if-not-exists flathub \
	  https://dl.flathub.org/repo/flathub.flatpakrepo
	flatpak install --user --noninteractive flathub \
	  org.gnome.Platform//$(FLATPAK_RUNTIME) \
	  org.gnome.Sdk//$(FLATPAK_RUNTIME) \
	  org.flatpak.Builder

flatpak-build: ## Build the Flatpak without installing it
	flatpak-builder --force-clean $(FLATPAK_KEEP) $(FLATPAK_DIR) $(FLATPAK_YML)

flatpak: ## Build and install the Flatpak for this user
	flatpak-builder --user --install --force-clean $(FLATPAK_KEEP) \
	  $(FLATPAK_DIR) $(FLATPAK_YML)

flatpak-run: ## Run the installed Flatpak
	flatpak run $(APP_ID) $(ARGS)

flatpak-shell: ## Shell in the sandbox at our module's build dir, to iterate
	flatpak-builder --force-clean --build-shell=$(FLATPAK_MODULE) \
	  $(FLATPAK_DIR) $(FLATPAK_YML)

flatpak-uninstall: ## Remove the installed Flatpak
	flatpak uninstall --user --noninteractive $(APP_ID)

flatpak-repo: ## Build and export to a local OSTree repo (for lint and bundle)
	flatpak-builder --force-clean $(FLATPAK_KEEP) --repo=$(FLATPAK_REPO) \
	  --mirror-screenshots-url=$(FLATPAK_MEDIA) --compose-url-policy=full \
	  $(FLATPAK_DIR) $(FLATPAK_YML)
	@if test -d $(FLATPAK_DIR)/screenshots; then \
	  ostree commit --repo=$(FLATPAK_REPO) --canonical-permissions \
	    --branch=screenshots/$(FLATPAK_ARCH) $(FLATPAK_DIR)/screenshots; \
	else \
	  echo "No $(FLATPAK_DIR)/screenshots: nothing was mirrored."; \
	fi

flatpak-lint: ## Lint the manifest as Flathub's reviewers do
	flatpak run --command=flatpak-builder-lint org.flatpak.Builder \
	  manifest $(FLATPAK_YML)

flatpak-lint-repo: flatpak-repo ## Lint the exported repo (needs a full export)
	flatpak run --command=flatpak-builder-lint org.flatpak.Builder \
	  repo $(FLATPAK_REPO)

flatpak-bundle: flatpak-repo ## Single-file .flatpak to hand to someone
	@mkdir -p dist
	flatpak build-bundle $(FLATPAK_REPO) $(BUNDLE) $(APP_ID)
	@echo "Created $(BUNDLE); install it with 'flatpak install --user $(BUNDLE)'"

flathub-branch: ## Check the Flathub clone is on the slit-scan branch
	@test -f $(FLATHUB_YML) || { \
	  echo "$(FLATHUB_YML) not found."; \
	  echo "The clone is probably not on the slit-scan branch:"; \
	  echo "  cd $(FLATHUB_DIR) && jj new slit-scan"; \
	  exit 1; }

flathub-sync: flathub-branch ## Diff the repo's manifest against the Flathub submission copy
	@diff -u $(FLATPAK_YML) $(FLATHUB_YML) && echo "In sync."

flathub-copy: flathub-branch ## Copy the manifest to the Flathub clone if out of sync
	@cmp -s $(FLATPAK_YML) $(FLATHUB_YML) && echo "In sync; nothing to copy." || { \
	  echo "Copying $(FLATPAK_YML) -> $(FLATHUB_YML)"; \
	  cp $(FLATPAK_YML) $(FLATHUB_YML); }

# ----------------------------------------------------- AUR: slit-scan --------

aur-prepare: ## Set pkgver, update checksums and .SRCINFO for slit-scan
	@test -d $(AUR_DEST)/.git || { echo "No AUR clone at $(AUR_DEST)"; exit 1; }
	@git ls-remote --exit-code --tags $(GITHUB_REMOTE) $(TAG) >/dev/null || \
	  { echo "$(TAG) is not on $(GITHUB_REMOTE); run 'make tag tag-push' first."; exit 1; }
	sed -i -E 's/^pkgver=.*/pkgver=$(VERSION)/; s/^pkgrel=.*/pkgrel=$(PKGREL)/' $(AUR_SRC)/PKGBUILD
	cp $(AUR_SRC)/PKGBUILD $(AUR_DEST)/PKGBUILD
	cd $(AUR_DEST) && updpkgsums && makepkg --printsrcinfo > .SRCINFO
	cp $(AUR_DEST)/PKGBUILD $(AUR_SRC)/PKGBUILD
	@echo "slit-scan $(VERSION)-$(PKGREL) ready in $(AUR_DEST); checksums copied back to $(AUR_SRC)"

aur-check: ## Lint all three PKGBUILDs with namcap
	namcap $(AUR_SRC)/PKGBUILD $(AUR_SRC_GIT)/PKGBUILD $(AUR_SRC_BIN)/PKGBUILD

aur-test: need-hekate aur-prepare ## Build the slit-scan package in a scratch copy
	@tmp=$$(mktemp -d) && cp $(AUR_DEST)/PKGBUILD $$tmp/ && \
	  cd $$tmp && makepkg -sf --noconfirm && namcap *.pkg.tar.zst; \
	  status=$$?; rm -rf $$tmp; exit $$status

aur-publish: readme-check aur-prepare ## Commit and push slit-scan to the AUR
	@cd $(AUR_DEST) && git --no-pager diff --stat && git --no-pager diff
	@printf "Push $(PKG_NAME) $(VERSION)-$(PKGREL) to the AUR? [y/N] "; \
	  read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }
	cd $(AUR_DEST) && git add PKGBUILD .SRCINFO && \
	  git commit -m "Update to $(VERSION)-$(PKGREL)" && git push

# ------------------------------------------------- AUR: slit-scan-git --------

aur-prepare-git: ## Copy the slit-scan-git PKGBUILD and regenerate .SRCINFO
	@test -d $(AUR_DEST_GIT)/.git || { echo "No AUR clone at $(AUR_DEST_GIT)"; exit 1; }
	cp $(AUR_SRC_GIT)/PKGBUILD $(AUR_DEST_GIT)/PKGBUILD
	cd $(AUR_DEST_GIT) && makepkg --printsrcinfo > .SRCINFO

aur-publish-git: aur-prepare-git ## Commit and push slit-scan-git (if changed)
	@cd $(AUR_DEST_GIT) && git diff --quiet HEAD -- PKGBUILD .SRCINFO && \
	  { echo "slit-scan-git: nothing to publish."; exit 0; } || true; \
	cd $(AUR_DEST_GIT) && git --no-pager diff; \
	printf "Push $(PKG_GIT) PKGBUILD changes to the AUR? [y/N] "; \
	read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }; \
	git add PKGBUILD .SRCINFO && git commit -m "Update PKGBUILD" && git push

# ------------------------------------------------- AUR: slit-scan-bin --------
# The binary is built by building the slit-scan package in a clean chroot
# (devtools' extra-$(BIN_ARCH)-build), so it links against current repo
# libraries and nothing from this machine. Its usr/ tree is repacked as
# $(BIN_TARBALL); the slit-scan-bin PKGBUILD just unpacks that.
# aur-prepare-bin stays local (checksum computed here); only
# aur-publish-bin uploads anything.

aur-prepare-bin: aur-prepare ## Chroot-build, pack the binary tarball, prepare slit-scan-bin
	@test -d $(AUR_DEST_BIN)/.git || { echo "No AUR clone at $(AUR_DEST_BIN)"; exit 1; }
	@command -v extra-$(BIN_ARCH)-build >/dev/null || \
	  { echo "extra-$(BIN_ARCH)-build not found; aura -S devtools"; exit 1; }
	rm -rf $(BIN_WORK)
	mkdir -p $(BIN_WORK)/pkg $(BIN_WORK)/root
	cp $(AUR_DEST)/PKGBUILD $(BIN_WORK)/pkg/
	cd $(BIN_WORK)/pkg && extra-$(BIN_ARCH)-build
	@set -- $(BIN_WORK)/pkg/$(PKG_NAME)-$(VERSION)-*-$(BIN_ARCH).pkg.tar.zst; \
	  test -f "$$1" || { echo "No $(PKG_NAME) package built in $(BIN_WORK)/pkg"; exit 1; }; \
	  echo "Repacking $$1"; \
	  bsdtar -xf "$$1" -C $(BIN_WORK)/root usr
	cd $(BIN_WORK)/root && bsdtar -caf $(CURDIR)/$(BIN_TARBALL) usr
	@sum=$$(sha256sum $(BIN_TARBALL) | cut -d' ' -f1) && \
	  sed -i -E "s/^pkgver=.*/pkgver=$(VERSION)/; s/^pkgrel=.*/pkgrel=$(BIN_PKGREL)/; \
	             s/^sha256sums=.*/sha256sums=('$$sum')/" $(AUR_SRC_BIN)/PKGBUILD && \
	  echo "$(BIN_TARBALL): $$sum"
	cp $(AUR_SRC_BIN)/PKGBUILD $(AUR_DEST_BIN)/PKGBUILD
	cd $(AUR_DEST_BIN) && makepkg --printsrcinfo > .SRCINFO
	@echo "slit-scan-bin $(VERSION)-$(BIN_PKGREL) ready in $(AUR_DEST_BIN); tarball in $(BIN_TARBALL)"

aur-publish-bin: aur-prepare-bin ## Upload the tarball to the GitHub release, push slit-scan-bin
	@test -n "$(GITHUB_REPO)" || { echo "Can't read owner/repo from remote $(GITHUB_REMOTE); set GITHUB_REPO=owner/repo"; exit 1; }
	@cd $(AUR_DEST_BIN) && git --no-pager diff --stat && git --no-pager diff
	@printf "Upload $(BIN_TARBALL_NAME) to $(GITHUB_REPO) $(TAG) and push $(PKG_BIN) $(VERSION)-$(BIN_PKGREL) to the AUR? [y/N] "; \
	  read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }
	gh release view $(TAG) --repo $(GITHUB_REPO) >/dev/null 2>&1 || \
	  gh release create $(TAG) --repo $(GITHUB_REPO) --verify-tag \
	    --title "$(PKG_NAME) $(VERSION)" --notes "Release $(VERSION)"
	gh release upload $(TAG) $(BIN_TARBALL) --repo $(GITHUB_REPO) --clobber
	cd $(AUR_DEST_BIN) && git add PKGBUILD .SRCINFO && \
	  git commit -m "Update to $(VERSION)-$(BIN_PKGREL)" && git push

# ---------------------------------------------------------- everything -------

release: readme-check build ## Tag, push tag, publish slit-scan to the AUR
	@printf "Release $(VERSION): tag $$(git rev-parse --short HEAD) as $(TAG) and push? [y/N] "; \
	  read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }
	$(MAKE) tag tag-push
	$(MAKE) aur-publish

# ---------------------------------------------------------------- clean ------

clean: ## Remove build products, keep CMake configuration
	-cmake --build $(BUILD_DIR) --target clean 2>/dev/null
	-cmake --build $(DEBUG_DIR) --target clean 2>/dev/null

clean-flatpak: ## Remove Flatpak build output
	rm -rf $(FLATPAK_DIR) $(FLATPAK_REPO) .flatpak-builder *.flatpak

clean-aur: ## Remove makepkg output from packaging/aur/
	find $(AUR_SRC) $(AUR_SRC_GIT) $(AUR_SRC_BIN) -mindepth 1 -maxdepth 1 ! -name PKGBUILD -exec rm -rf {} +

distclean: clean-flatpak clean-aur ## Remove every build directory and dist/
	rm -rf $(BUILD_DIR) $(DEBUG_DIR) dist
