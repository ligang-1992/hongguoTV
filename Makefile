# Mac 试验客户端：构建并运行
JDK17 := $(shell /usr/libexec/java_home -v 17)
GRADLE ?= gradle
APP := outputs/mac/hongguoMac.app

.PHONY: desktop-mac

desktop-mac:
	@osascript -e 'quit app "hongguoMac"' 2>/dev/null || true; \
	i=0; while pgrep -f "$(APP)/Contents/MacOS/hongguoMac" >/dev/null && [ $$i -lt 15 ]; do sleep 1; i=$$((i+1)); done; \
	pgrep -f "$(APP)/Contents/MacOS/hongguoMac" >/dev/null && pkill -f "$(APP)/Contents/MacOS/hongguoMac" || true
	JAVA_HOME="$(JDK17)" HONGGUOTV_GRADLE="$(GRADLE)" bash scripts/build-mac.sh
	open "$(APP)"
