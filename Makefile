.PHONY: interop interop-ci interop-sctp-multihoming

interop:
	bash scripts/interop/lab.sh local

interop-ci:
	bash scripts/interop/lab.sh ci

interop-sctp-multihoming:
	bash scripts/interop/multihoming.sh
