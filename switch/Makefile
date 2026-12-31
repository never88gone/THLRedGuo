.PHONY: all switch desktop clean deps

BUILD_DIR ?= build-switch
DOCKER_IMAGE ?= devkitpro/devkita64:latest

all: switch

switch:
	@test -n "$(DEVKITPRO)" || (echo "请先设置 DEVKITPRO 或运行 make docker-switch"; exit 1)
	cmake -B $(BUILD_DIR) -G Ninja \
		-DCMAKE_TOOLCHAIN_FILE=$(DEVKITPRO)/cmake/Switch.cmake \
		-DPLATFORM_SWITCH=ON \
		-DPLATFORM_DESKTOP=OFF \
		-DUSE_BOREALIS=ON \
		-DUSE_QUICKJS=ON \
		-DUSE_SYSTEM_CURL=ON \
		-DUSE_SYSTEM_MPV=ON \
		-DUSE_MBEDTLS=ON \
		-DCMAKE_BUILD_TYPE=Release
	cmake --build $(BUILD_DIR) -j$$(nproc 2>/dev/null || sysctl -n hw.ncpu)

docker-switch:
	docker run --rm -v "$(CURDIR)/..:/workspace" -w /workspace/switch $(DOCKER_IMAGE) \
		bash -lc "cmake -B build-switch -G Ninja -DCMAKE_TOOLCHAIN_FILE=\$$DEVKITPRO/cmake/Switch.cmake -DPLATFORM_SWITCH=ON -DPLATFORM_DESKTOP=OFF -DCMAKE_BUILD_TYPE=Release && cmake --build build-switch -j\$$(nproc)"

desktop:
	cmake -B build-desktop -G Ninja \
		-DPLATFORM_SWITCH=OFF \
		-DPLATFORM_DESKTOP=ON \
		-DCMAKE_BUILD_TYPE=Debug
	cmake --build build-desktop -j$$(sysctl -n hw.ncpu 2>/dev/null || nproc)

clean:
	rm -rf $(BUILD_DIR) build-desktop
