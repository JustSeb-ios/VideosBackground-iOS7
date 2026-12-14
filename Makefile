ARCHS = armv7
TARGET = iphone:clang:9.3:7.0

SDK_PATH := $(firstword $(wildcard $(THEOS)/sdks/iPhoneOS*.sdk))
export SYSROOT = $(SDK_PATH)
export TARGET_SYSROOT = $(SDK_PATH)
export IPHONEOS_DEPLOYMENT_TARGET = 7.0
export TARGET_IPHONEOS_DEPLOYMENT_VERSION = 7.0
export THEOS_PLATFORM_SDK_ROOT = $(THEOS)/sdks

THEOS_PACKAGE_SCHEME =

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = VideosBackground
VideosBackground_FILES = Tweak.xm
VideosBackground_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
VideosBackground_FRAMEWORKS = UIKit MediaPlayer AVFoundation
VideosBackground_LDFLAGS = -Wl,-no_compact_unwind

include $(THEOS_MAKE_PATH)/tweak.mk
