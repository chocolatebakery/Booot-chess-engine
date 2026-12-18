# OpenBench's generic DATAGEN role. The playing engine has not yet been onboarded.
FPC ?= fpc
EXE ?= booot_openbench_datagen

# Free Pascal may not search the GCC runtime directory on Linux. Keep the
# Windows build unchanged and add the directory only when GCC provides it.
ifneq ($(OS),Windows_NT)
FPC_GCC_CRT := $(shell gcc -print-file-name=crtbeginS.o 2>/dev/null)
ifneq ($(wildcard $(FPC_GCC_CRT)),)
FPC_PLATFORM_FLAGS := -Fl$(dir $(FPC_GCC_CRT))
endif
endif

.PHONY: all
all:
ifeq ($(OPENBENCH_DATAGEN),1)
	$(FPC) $(FPC_PLATFORM_FLAGS) -Mdelphi -Rintel -O2 -o"$(EXE)" booot_atomic.dpr
else
	$(error Only the OpenBench DATAGEN role is currently supported)
endif
