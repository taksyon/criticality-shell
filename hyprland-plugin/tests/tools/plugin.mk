# hyprland-plugin/tests/tools/plugin.mk
# Out-of-tree, incremental build of the plugin (build.sh dev runs it). Same
# compiler, same flags and same SOURCES as the plugin's own Makefile (NAME
# and SOURCES are read from it), but one object per source in $(OUT), so
# only changed files compile again, and with warnings on.
#   make -f plugin.mk SRC=<dir with the Makefile> OUT=<build dir>
SRC     ?= $(error SRC unset)
OUT     ?= $(error OUT unset)
NAME    := $(shell sed -n 's/^NAME *= *//p' $(SRC)/Makefile)
SOURCES := $(shell sed -n 's/^SOURCES *= *//p' $(SRC)/Makefile)
CXX     ?= g++
BASE    := -fPIC -fno-gnu-unique -std=c++26 -O2 $(shell pkg-config --cflags pixman-1 libdrm hyprland)
WARN    ?= -Wall -Wextra
OBJS    := $(addprefix $(OUT)/,$(SOURCES:.cpp=.o))

$(OUT)/$(NAME).so: $(OBJS)
	$(CXX) -shared -fPIC -fno-gnu-unique $(OBJS) -o $@

$(OUT)/%.o: $(SRC)/%.cpp | $(OUT)
	@mkdir -p $(dir $@)
	$(CXX) $(BASE) $(WARN) -MMD -MP -c $< -o $@

$(OUT):
	mkdir -p $@

-include $(OBJS:.o=.d)
