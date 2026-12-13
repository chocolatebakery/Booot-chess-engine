# OpenBench's generic DATAGEN role. The playing engine has not yet been onboarded.
FPC ?= fpc
EXE ?= booot_openbench_datagen

.PHONY: all
all:
ifeq ($(OPENBENCH_DATAGEN),1)
	$(FPC) -Mdelphi -Rintel -O2 -o"$(EXE)" booot_atomic.dpr
else
	$(error Only the OpenBench DATAGEN role is currently supported)
endif
