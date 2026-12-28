CC ?= clang
PKG_CONFIG ?= pkg-config

CFLAGS_BASE := -std=c11 -fPIC -O2 -Wall -Wextra -Werror -Wformat=2 -Wshadow \
               -fstack-protector-strong -D_FORTIFY_SOURCE=2
LDFLAGS_BASE := -shared -Wl,--as-needed -Wl,-z,relro,-z,now

XFCE_CFLAGS := $(shell $(PKG_CONFIG) --cflags libxfce4panel-2.0 gtk+-3.0)
XFCE_LIBS := $(shell $(PKG_CONFIG) --libs libxfce4panel-2.0 gtk+-3.0)

TARGET := libpomodoro-xfce.so

.PHONY: all clean

all: $(TARGET)

$(TARGET): pomodoro-panel.c
	$(CC) $(CFLAGS_BASE) $(XFCE_CFLAGS) -o $@ $< $(LDFLAGS_BASE) $(XFCE_LIBS)

clean:
	rm -f -- $(TARGET)
