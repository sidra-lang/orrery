MACOSX_DEPLOYMENT_TARGET ?= 14.0
export MACOSX_DEPLOYMENT_TARGET

.PHONY: check audit-dag verify verify-real verify-protocol test test-roguelike build roguelike-web roguelike-native serve-roguelike all clean

check:
	sidra check
	cd examples/roguelike && sidra check
	cd examples/roguelike/native && sidra check

audit-dag:
	@if grep -rnE "^use (orrery\.(argus|view)|three|carafe|roguelike|sys\.(io|fs|time|net)|std\.rand)" src/sim/; then \
		echo "DAG_AUDIT_FAIL: forbidden import in src/sim/"; exit 1; \
	fi
	@if grep -rnE "^use (orrery\.view|three|carafe|roguelike)" src/argus/; then \
		echo "DAG_AUDIT_FAIL: forbidden upward import in src/argus/"; exit 1; \
	fi
	@if grep -rnE "^use (three|carafe|roguelike)" src/view/; then \
		echo "DAG_AUDIT_FAIL: forbidden upward import in src/view/"; exit 1; \
	fi
	@echo "DAG_AUDIT_OK"

verify:
	sidra verify --timeout 15000 --check-wired --allow-pub-unwired
	sidra verify --pkg orrery=./src --timeout 15000 --check-wired --allow-pub-unwired examples/roguelike/src/kernel.sdr
	$(MAKE) verify-real
	$(MAKE) verify-protocol

verify-real:
	sidra verify --pkg orrery=./src --timeout 15000 --float-model real verify/spatial_geom_verify.sdr
	sidra verify --pkg orrery=./src --timeout 15000 --float-model real verify/viewport_geom_verify.sdr

verify-protocol:
	sidra verify --pkg orrery=./src --timeout 30000 verify/entity_slot_protocol.sdr --protocol --induction
	sidra verify --pkg orrery=./src --timeout 30000 verify/fixed_step_protocol.sdr --protocol --induction
	sidra verify --pkg orrery=./src --timeout 30000 verify/input_routing_protocol.sdr --protocol --induction
	sidra verify --pkg orrery=./src --timeout 30000 verify/audio_voice_protocol.sdr --protocol --induction
	sidra verify --pkg orrery=./src --pkg roguelike=./examples/roguelike/src --dep roguelike:orrery=orrery --timeout 30000 verify/roguelike_protocol.sdr --protocol --induction

test:
	sidra test
	$(MAKE) test-roguelike

test-roguelike:
	cd examples/roguelike && sidra test

build:
	mkdir -p build
	sidra build -o build/orrery

roguelike-web:
	mkdir -p examples/roguelike/build/web
	cd examples/roguelike && sidra build --target wasm-gc -o build/web/roguelike.wasm

roguelike-native:
	mkdir -p build
	cd examples/roguelike/native && sidra build --target native -o ../../../build/roguelike_metal

serve-roguelike: roguelike-web
	python3 -m http.server 8765 --bind 127.0.0.1 --directory examples/roguelike/build/web

all: check audit-dag verify test build roguelike-web roguelike-native

clean:
	rm -rf build dist examples/roguelike/build
