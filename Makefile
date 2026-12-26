.PHONY: check verify verify-real verify-protocol test all clean

check:
	sidra check

verify:
	sidra verify --timeout 15000 --check-wired --allow-pub-unwired
	$(MAKE) verify-real
	$(MAKE) verify-protocol

verify-real:
	sidra verify --pkg orrery=./src --timeout 15000 --float-model real verify/spatial_geom_verify.sdr

verify-protocol:
	sidra verify --pkg orrery=./src --timeout 30000 verify/entity_slot_protocol.sdr --protocol --induction
	sidra verify --pkg orrery=./src --timeout 30000 verify/fixed_step_protocol.sdr --protocol --induction
	sidra verify --pkg orrery=./src --timeout 30000 verify/input_routing_protocol.sdr --protocol --induction

test:
	sidra test

all: check verify test

clean:
	rm -rf build dist
