.PHONY: kindle mac test assets arm screenshots

kindle: assets
	sh src/build-arm.sh build/arm kindle
	sh port/build.sh build/arm/musl-dev.apk build/port
	python3 -B port/package.py build
	@echo "Copy build/folio.koplugin to koreader/plugins/ on your Kindle."

assets:
	python3 -B tools/prepare.py
	swiftc -module-cache-path build/module-cache src/Assets.swift -o build/assets
	build/assets src/plates.png guest/usr/share/folio/print.bin

arm: assets
	python3 -B tools/prepare.py --qemu
	sh src/build-arm.sh build/arm

mac: arm
	sh mac/bundle.sh build
	@echo "Open build/Folio.app to start the emulator."

test: kindle
	python3 -B tools/prepare.py --test
	sh src/build-arm.sh build/arm
	sh port/build.sh build/arm/musl-dev.apk build/port --test
	python3 -B port/test.py build/port
	python3 -B port/validate.py

screenshots: kindle
	python3 -B tools/prepare.py --qemu
	python3 -B tools/screenshots.py
