APPIMAGETOOL_URL=https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage
APPIMAGETOOL=appimagetool-x86_64.AppImage
DTIPREP_URL=https://www.nitrc.org/frs/download.php/10085/DTIPrepTools-1.2.8-Linux.tar.gz
ICON_URL=https://www.nitrc.org/project/screenshot.php?group_id=283&screenshot_id=772
TARBALL=DTIPrepTools-1.2.8-Linux.tar.gz

APPDIR=DTIPrep.AppDir

DTIPrep.AppImage: $(APPDIR)/lib $(APPDIR)/bin/DTIPrep $(APPDIR)/etc/fonts $(APPDIR)/AppRun $(APPDIR)/dtiprep.png $(APPDIR)/dtiprep.desktop $(APPIMAGETOOL)
	./$(APPIMAGETOOL) $(APPDIR) $@

$(APPDIR)/AppRun: res/AppRun
	install $< $@

$(APPDIR)/dtiprep.desktop: res/DTIPrep.desktop
	cp $< $@

$(APPDIR)/dtiprep.png:
	mkdir -p $(APPDIR)
	wget -O $@ '$(ICON_URL)'

$(APPDIR)/lib: dependencies
	mkdir -p $@

# copy linked object files
	xargs -I '%' podman cp -L dtiprep-dependencies:/usr/lib/x86_64-linux-gnu/'%' $@ < so_dependencies.txt

# copy libGLU drivers
	podman cp dtiprep-dependencies:/usr/lib/x86_64-linux-gnu/dri $@

# create symlinks libFoobar.so.1.2 -> libFoobar.so.1.2.3
	cd $@ && fd --type f --exact-depth 1 'lib.+\.so\.\d+' --exec bash -c 'ln -svf {/} `sed -E "s/\.[0-9]+$$//" <<< {/}`'
# create symlinks libFoobar.so.1 -> libFoobar.so.1.2
	cd $@ && fd --type l --exact-depth 1 'lib.+\.so\.\d+\.\d+' --exec bash -c 'ln -svf {/} `sed -E "s/\.[0-9]+$$//" <<< {/}`'

# fontconfig files (not strictly necessary, but helps to avoid warnings)
$(APPDIR)/etc/fonts: dependencies
	mkdir -p $(APPDIR)/etc
	podman cp dtiprep-dependencies:/etc/fonts $(APPDIR)/etc

# install system dependencies using podman and ubuntu 18.04
dependencies:
	[ -n "`podman ps -n 1 -f name=dtiprep-dependencies -q`" ] \
	  || podman run --name dtiprep-dependencies ubuntu:18.04 bash -c '\
			apt-get update && \
			apt-get install --no-install-recommends -y libqtgui4 libjpeg62 libtiff5 libglu1-mesa \
	  '

# download and extract DTIPrep
$(APPDIR)/bin/DTIPrep: $(TARBALL)
	mkdir -p $(APPDIR)/bin
	tar xf $< -C $(APPDIR)/bin
	rm -v $(APPDIR)/bin/DTIPrepTools-*/bin/libstdc++.so.6 # troublemaker
	mv -v $(APPDIR)/bin/DTIPrepTools-*/bin/* $(APPDIR)/bin
	rm -rv $(APPDIR)/bin/DTIPrepTools-*

$(TARBALL):
	wget -O $@ $(DTIPREP_URL)

$(APPIMAGETOOL):
	wget -O $@ $(APPIMAGETOOL_URL)
	chmod +x $(APPIMAGETOOL)

# Copy all contents of lib to host
x86_64-linux-gnu: dependencies
	podman cp dtiprep-dependencies:/usr/lib/x86_64-linux-gnu .

# Run DTIPrep on the metal for the purpose of runtime analysis
run: x86_64-linux-gnu $(APPDIR)/bin/DTIPrep $(APPDIR)/etc/fonts
	env LD_LIBRARY_PATH=$(CURDIR)/x86_64-linux-gnu LIBGL_DRIVERS_PATH=$(CURDIR)/x86_64-linux-gnu/dri FONTCONFIG_PATH=$(CURDIR)/$(APPDIR)/etc/fonts ./$(APPDIR)/bin/DTIPrep

# Produce list of .so file dependencies by analyzing a currently running DTIPrep process
so_dependencies.txt:
	cat /proc/`pidof DTIPrep`/maps | awk '{print $$6}' | grep -oP "(?<=$(CURDIR)/x86_64-linux-gnu/(?!dri/)).+" | sort | uniq > $@

clean:
	$(RM) -r $(APPDIR) $(APPIMAGETOOL) x86_64-linux-gnu
	podman rm -f dtiprep-dependencies

.PHONY: clean dependencies run
