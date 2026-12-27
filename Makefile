CROSS ?= aarch64-linux-gnu-
BOARD ?= virt
CAMERA ?= 0
CAMERA_TEST_PATTERN ?= 1
CAMERA_SELFTEST ?= 0
CAMERA_FULL_RES ?= 0
CAMERA_LIVE ?= 0
CAMERA_LIVE_HR ?= 0
PCA9685 ?= 0
SDHOST_SELFTEST ?= 0
IMAGINE ?= 0
ROI ?= 0
ROI_SELFTEST ?= 0
METHODS ?= 0
ifeq ($(CAMERA_FULL_RES),1)
BUILD_FR := -fr1
else
BUILD_FR :=
endif
ifeq ($(CAMERA_LIVE),1)
BUILD_LIVE := -live1
else
BUILD_LIVE :=
endif
ifeq ($(CAMERA_LIVE_HR),1)
BUILD_LIVEHR := -livehr1
else
BUILD_LIVEHR :=
endif
ifeq ($(PCA9685),1)
BUILD_PCA := -pca1
else
BUILD_PCA :=
endif
ifeq ($(SDHOST_SELFTEST),1)
BUILD_SD := -sd1
else
BUILD_SD :=
endif
ifeq ($(IMAGINE),1)
BUILD_IMG := -im1
else
BUILD_IMG :=
endif
ifeq ($(ROI),1)
BUILD_ROI := -roi1
else
BUILD_ROI :=
endif
ifeq ($(METHODS),1)
BUILD_MTH := -mth1
else
BUILD_MTH :=
endif
ifeq ($(CAMERA),1)
BUILD := build/$(BOARD)-camera-tp$(CAMERA_TEST_PATTERN)-st$(CAMERA_SELFTEST)$(BUILD_FR)$(BUILD_LIVE)$(BUILD_LIVEHR)$(BUILD_PCA)$(BUILD_SD)$(BUILD_IMG)$(BUILD_ROI)$(BUILD_MTH)
else
BUILD := build/$(BOARD)$(BUILD_FR)$(BUILD_LIVE)$(BUILD_LIVEHR)$(BUILD_PCA)$(BUILD_SD)$(BUILD_IMG)$(BUILD_ROI)$(BUILD_MTH)
endif
BOARD_DIR := kernel/board/$(BOARD)
ASFLAGS := --defsym CAMERA=$(CAMERA) --defsym CAMERA_FULL_RES=$(CAMERA_FULL_RES) --defsym CAMERA_LIVE=$(CAMERA_LIVE) --defsym CAMERA_LIVE_HR=$(CAMERA_LIVE_HR) --defsym PCA9685=$(PCA9685) --defsym SDHOST_SELFTEST=$(SDHOST_SELFTEST) --defsym IMAGINE=$(IMAGINE) --defsym ROI=$(ROI) --defsym ROI_SELFTEST=$(ROI_SELFTEST) --defsym METHODS=$(METHODS)

KERNEL := $(BUILD)/sparkos.elf
IMAGE := $(BUILD)/sparkos.bin

SRCS := kernel/arch/arm64/boot.S \
        kernel/spark/judge.S \
        kernel/spark/midx.S \
        kernel/spark/cw.S \
        kernel/spark/whole.S \
        kernel/spark/objid.S \
        kernel/spark/levels.S \
        kernel/spark/predict.S \
        kernel/spark/structgen.S \
        kernel/spark/ns.S \
        kernel/spark/main.S \
        kernel/spark/v311.S \
        kernel/spark/value.S \
        kernel/spark/identity.S \
        kernel/spark/graph.S \
        kernel/spark/vars.S \
        kernel/spark/sensors.S \
        kernel/spark/pca9685.S \
        kernel/spark/sdhost.S \
        kernel/spark/storage.S \
        kernel/spark/arddisk.S \
        kernel/spark/ardapi.S \
        kernel/spark/probe.S \
        kernel/spark/task.S \
        kernel/spark/imagine.S

ifeq ($(CAMERA),1)
ifneq ($(BOARD),rpi3)
$(error CAMERA=1 is only supported for BOARD=rpi3)
endif
SRCS += kernel/spark/camera.S
ASFLAGS += --defsym CAMERA_TEST_PATTERN=$(CAMERA_TEST_PATTERN)
ASFLAGS += --defsym CAMERA_SELFTEST=$(CAMERA_SELFTEST)
endif

ifeq ($(CAMERA_FULL_RES),1)
ifneq ($(BOARD),rpi3)
$(error CAMERA_FULL_RES=1 is only supported for BOARD=rpi3)
endif
SRCS += kernel/spark/fullres.S
SRCS += kernel/spark/livev4.S
endif

ifeq ($(IMAGINE),1)
ifneq ($(BOARD),rpi3)
$(error IMAGINE=1 is only supported for BOARD=rpi3)
endif
endif

ifeq ($(ROI),1)
ifneq ($(BOARD),rpi3)
$(error ROI=1 is only supported for BOARD=rpi3)
endif
ifeq ($(CAMERA_FULL_RES),0)
$(error ROI=1 requires CAMERA_FULL_RES=1)
endif
SRCS += kernel/spark/roi.S
endif

ifeq ($(ROI_SELFTEST),1)
ifeq ($(ROI),0)
$(error ROI_SELFTEST=1 requires ROI=1)
endif
endif

ifeq ($(METHODS),1)
ifneq ($(BOARD),rpi3)
$(error METHODS=1 is only supported for BOARD=rpi3)
endif
ifeq ($(IMAGINE),0)
$(error METHODS=1 requires IMAGINE=1)
endif
ifeq ($(ROI),0)
$(error METHODS=1 requires ROI=1)
endif
ifeq ($(CAMERA_FULL_RES),0)
$(error METHODS=1 requires CAMERA_FULL_RES=1)
endif
SRCS += kernel/spark/method.S
SRCS += kernel/spark/tpl.S
SRCS += kernel/spark/mzone.S
endif

ifeq ($(CAMERA_LIVE),1)
ifeq ($(CAMERA_FULL_RES),1)
ifneq ($(CAMERA),1)
$(error CAMERA_LIVE=1 requires CAMERA=1)
endif
else
$(error CAMERA_LIVE=1 requires CAMERA_FULL_RES=1)
endif
endif

ifeq ($(CAMERA_LIVE_HR),1)
ifeq ($(CAMERA_FULL_RES),1)
ifneq ($(CAMERA),1)
$(error CAMERA_LIVE_HR=1 requires CAMERA=1)
endif
else
$(error CAMERA_LIVE_HR=1 requires CAMERA_FULL_RES=1)
endif
ifeq ($(CAMERA_LIVE),1)
$(error CAMERA_LIVE=1 and CAMERA_LIVE_HR=1 are mutually exclusive)
endif
endif

OBJS := $(patsubst kernel/%.S,$(BUILD)/%.o,$(SRCS))

ifeq ($(BOARD),rpi3)
QEMU := qemu-system-aarch64 -M raspi3b -m 1024
FW_IMAGE := $(BUILD)/kernel8.img
else
QEMU := qemu-system-aarch64 -M virt -cpu cortex-a57 -m 256
endif

all: $(KERNEL) $(IMAGE) $(FW_IMAGE)

$(BUILD)/%.o: kernel/%.S $(BOARD_DIR)/board.inc
	@mkdir -p $(dir $@)
	$(CROSS)as -I $(BOARD_DIR) $(ASFLAGS) -o $@ $<

$(KERNEL): $(OBJS) $(BOARD_DIR)/linker.ld
	$(CROSS)ld -T $(BOARD_DIR)/linker.ld -o $@ $(OBJS)

$(IMAGE): $(KERNEL)
	$(CROSS)objcopy -O binary $< $@

$(FW_IMAGE): $(KERNEL)
	$(CROSS)objcopy -O binary $< $@

run: all
	timeout 8 $(QEMU) -nographic -nic none -kernel $(KERNEL) || true

test:
	bash tests/run_qemu.sh

test-camera:
	bash tests/run_camera_selftest.sh

test-camera-fullres:
	bash tests/run_camera_fullres_selftest.sh

test-sdhost:
	bash tests/run_sdhost_selftest.sh

test-imagine:
	bash tests/run_imagine_selftest.sh

test-roi:
	bash tests/run_roi_selftest.sh

test-methods:
	bash tests/run_methods_selftest.sh

sdcard:
	bash tools/prepare_sdcard.sh

clean:
	rm -rf build
.PHONY: all run test test-camera test-camera-fullres test-sdhost test-imagine test-roi test-methods sdcard clean
