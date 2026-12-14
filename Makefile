TARGET = iphone:clang:9.3:7.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = Videos

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = VideosBackground
VideosBackground_FILES = Tweak.xm
VideosBackground_FRAMEWORKS = UIKit AVFoundation MediaPlayer
VideosBackground_CFLAGS = -fobjc-arc -Wno-unused-parameter
VideosBackground_LDFLAGS = -lgcc_s.1 -lc++abi
VideosBackground_USE_MODULES = 0

include $(THEOS_MAKE_PATH)/tweak.mk
