/*
 * Load the built plugin into a real OBS.app's libobs, the way OBS does, and
 * check that the GameStream Receiver source registers.
 *
 * Built and run by scripts/macos-load-test.sh. The test executable is placed
 * inside a copy of OBS.app (Contents/MacOS) so the plugin's runtime search
 * path (@executable_path/../Frameworks) finds OBS's Qt and libobs, exactly as
 * it does when OBS itself loads the plugin.
 */
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

#define SOURCE_ID "obs_gamestream_receiver"

static int fail(const char *message, const char *detail)
{
	fprintf(stderr, "FAIL: %s%s%s\n", message, detail ? ": " : "", detail ? detail : "");
	return 1;
}

int main(int argc, char **argv)
{
	if (argc < 3) {
		fprintf(stderr, "usage: %s <path/to/plugin.plugin> <config directory>\n", argv[0]);
		return 2;
	}
	void *obs = dlopen("@executable_path/../Frameworks/libobs.framework/Versions/A/libobs", RTLD_NOW | RTLD_GLOBAL);
	if (!obs)
		return fail("could not load libobs from OBS.app", dlerror());

	bool (*startup)(const char *, const char *, void *) = (bool (*)(const char *, const char *, void *))dlsym(obs, "obs_startup");
	int (*open_module)(void **, const char *, const char *) = (int (*)(void **, const char *, const char *))dlsym(obs, "obs_open_module");
	bool (*init_module)(void *) = (bool (*)(void *))dlsym(obs, "obs_init_module");
	uint32_t (*output_flags)(const char *) = (uint32_t (*)(const char *))dlsym(obs, "obs_get_source_output_flags");
	const char *(*display_name)(const char *) = (const char *(*)(const char *))dlsym(obs, "obs_source_get_display_name");
	if (!startup || !open_module || !init_module || !output_flags || !display_name)
		return fail("libobs is missing an expected function", NULL);

	if (!startup("en-US", argv[2], NULL))
		return fail("obs_startup failed", NULL);

	char binary[4096], data[4096];
	snprintf(binary, sizeof(binary), "%s/Contents/MacOS/obs-gamestream-receiver", argv[1]);
	snprintf(data, sizeof(data), "%s/Contents/Resources/", argv[1]);

	void *module = NULL;
	int result = open_module(&module, binary, data);
	if (result != 0) {
		char code[32];
		snprintf(code, sizeof(code), "error %d (see the dlopen message above)", result);
		return fail("OBS could not open the plugin", code);
	}
	if (!init_module(module))
		return fail("the plugin's obs_module_load returned false", NULL);

	uint32_t flags = output_flags(SOURCE_ID);
	if (!flags)
		return fail("the source '" SOURCE_ID "' was not registered", NULL);
	const char *name = display_name(SOURCE_ID);
	printf("PASS: OBS loaded the plugin and registered \"%s\" (output flags 0x%x)\n", name ? name : SOURCE_ID, flags);
	fflush(stdout);
	/* Skip obs_shutdown: only loading is under test. */
	_exit(0);
}
