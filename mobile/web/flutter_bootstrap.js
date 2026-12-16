{{flutter_js}}
{{flutter_build_config}}

// Starts the app; the ProLink loading logo goes away once the app is ready to draw.
_flutter.loader.load({
  onEntrypointLoaded: async function (engineInitializer) {
    const appRunner = await engineInitializer.initializeEngine();
    const loading = document.getElementById('loading');
    if (loading) loading.remove();
    await appRunner.runApp();
  },
});
