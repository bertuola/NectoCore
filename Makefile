.PHONY: interop interop-ci

interop:
	bash scripts/interop/lab.sh local

interop-ci:
	bash scripts/interop/lab.sh ci
