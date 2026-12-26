.PHONY: check audit-dag verify verify-real verify-protocol test build all clean

check:
	sidra check

audit-dag:
	@if grep -rnE "^use (orrery\.(argus|view)|three|carafe|sys\.(io|fs|time|net)|std\.rand)" src/sim/; then \
		echo "DAG_AUDIT_FAIL: forbidden import in src/sim/"; exit 1; \
	fi
	@if grep -rnE "^use (orrery\.view|three|carafe)" src/argus/; then \
		echo "DAG_AUDIT_FAIL: forbidden upward import in src/argus/"; exit 1; \
	fi
	@echo "DAG_AUDIT_OK"

verify:
	sidra verify --timeout 15000 --check-wired --allow-pub-unwired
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

test:
	sidra test

build:
	mkdir -p build
	sidra build -o build/orrery

all: check audit-dag verify test build

clean:
	rm -rf build dist
