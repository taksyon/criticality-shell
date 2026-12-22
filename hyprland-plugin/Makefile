# hyprland-plugin/Makefile
# Without Nix: needs the running Hyprland's headers (pkg-config hyprland).
#   make && hyprctl plugin load "$PWD/criticality-scram.so"
# Rebuild after every Hyprland update.
NAME     = criticality-scram
SOURCES  = main.cpp Scram.cpp FocusLeave.cpp PalmGuard.cpp Shape.cpp ShapeDecoration.cpp ShapeInput.cpp shape/ShapeGeom.cpp shape/ShapeSpec.cpp
HEADERS  = Scram.hpp FocusLeave.hpp PalmGuard.hpp Shape.hpp ShapeDecoration.hpp globals.hpp shader.hpp shape/ShapeGeom.hpp shape/ShapeSpec.hpp shape/DrawLogic.hpp shape/HitLogic.hpp shape/shaders.hpp
CXX     ?= g++
CXXFLAGS += -shared -fPIC -fno-gnu-unique -std=c++26 -O2 \
            $(shell pkg-config --cflags pixman-1 libdrm hyprland)
PREFIX  ?= /usr/local

all: $(NAME).so

$(NAME).so: $(SOURCES) $(HEADERS)
	$(CXX) $(CXXFLAGS) $(SOURCES) -o $@

install: $(NAME).so
	install -Dm755 $(NAME).so $(DESTDIR)$(PREFIX)/lib/$(NAME).so

clean:
	rm -f $(NAME).so

.PHONY: all install clean
