TOP = /workspace/scratch-kianv-plus/mp/src
include $(TOP)/py/mkenv.mk
QSTR_DEFS =
MICROPY_ROM_TEXT_COMPRESSION ?= 0
include $(TOP)/py/py.mk
include $(TOP)/extmod/extmod.mk
CROSS_COMPILE = $(BIN)/x-
INC += -I. -I$(TOP) -I$(BUILD)
CFLAGS += $(INC) -std=c99 -Os -ffreestanding -fno-builtin -ffunction-sections -fdata-sections -w -DNDEBUG $(CFLAGS_EXTRA)
SRC_C = main.c script.c shared/readline/readline.c shared/runtime/pyexec.c shared/runtime/stdout_helpers.c shared/runtime/gchelper_native.c shared/libc/string0.c $(SRC_EXTMOD_C)
SRC_S = shared/runtime/gchelper_rv32i.s
OBJ += $(PY_CORE_O) $(addprefix $(BUILD)/,$(SRC_C:.c=.o)) $(addprefix $(BUILD)/,$(SRC_S:.s=.o)) $(BUILD)/start.o
SRC_QSTR += main.c shared/readline/readline.c shared/runtime/pyexec.c $(SRC_EXTMOD_C)
all: $(BUILD)/firmware.elf
$(BUILD)/firmware.elf: $(OBJ)
	$(CC) -nostdlib -static -Wl,--gc-sections -Wl,-T,link.ld -o $@ $^ $(LIBS)
include $(TOP)/py/mkrules.mk
