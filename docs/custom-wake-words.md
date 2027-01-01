# Custom Wake Word Models

[Voice Satellite](voice-satellite.md) ships with wake words for all four of its built-in engines. You can add your own models on top of those. They live on the kiosk, show up in **Wake word 1** and **Wake word 2** next to the built-in ones and follow the kiosk's fleet leader when there is one.

## Add a model

On the device, open **Settings > Voice Satellite > Wake Word** and tap **Add models** under **Custom Models**. In the remote admin, open the same page and press **Add**. Pick every file of one or more models at once. Each model is checked before it is kept: its files have to parse and load, so a bad file never reaches the wake word engine. A file that fails is refused with the reason.

What each engine needs:

| Engine | Files |
| --- | --- |
| KS-Wake | `name.kswake` |
| microWakeWord | `name.json` and `name.tflite` |
| openWakeWord | `name.onnx` or `name.tflite` |
| vsWakeWord | `name.json` and `name.onnx` |

The engine is detected from the files. A `.kswake` file is an encrypted `KSWW0002` keyword pack for KS-Wake. The shared KS-Wake backbone pack is refused if picked by mistake. A `.json` with a `micro` section is a microWakeWord manifest, the format [microWakeWord trainers](https://github.com/kahrendt/microWakeWord) produce. A `.json` with the `vs-wake-word-ctc-v1` format is a vsWakeWord manifest. A `.onnx` or `.tflite` file without a manifest is an openWakeWord classifier in either format the [openWakeWord](https://github.com/dscripka/openWakeWord) training notebook exports. Custom models follow the **Wake word sensitivity** and **Fine-tune sensitivity** settings like the built-in ones do.

The file name is the model's id. A custom model with the id of a built-in one (such as `hey_jarvis.kswake` or `hey_jarvis.onnx`) replaces it. Adding a model with the name of one you already uploaded replaces that too.

## Pick or remove a model

Custom models join the choices of **Wake word 1** and **Wake word 2** higher on the same page for the active engine. The list under **Custom Models** marks models for the other engines as not in use. Those two rows are also the kiosk's Wake word selects in Home Assistant, so automations can change them.

To remove an uploaded model, tap the delete button next to it under **Custom Models** on the device or in the remote admin and confirm **Delete**. If the deleted model was replacing a built-in wake word, the built-in one returns right away. If it was a custom wake word in use, the kiosk switches to an available wake word and refreshes Home Assistant's selects.

A model is named after the wake word in its manifest, or after its file name when there is none (`hey_friday.kswake` or `hey_friday_v3_q8.kswake` becomes Hey Friday). No two wake words can share a name, so a custom model named like one already offered goes by its file name instead.

## Fleets

A fleet leader passes its custom models to every follower whose profile syncs **Voice Satellite**. Followers mirror the leader: they get the models it has, lose the ones it deleted and cannot add or delete models themselves. A follower that was offline catches up on its next sync. Files are compared by their checksum, so an unchanged set costs one small request per sync.

## Home Assistant's own folder

Home Assistant offers microWakeWord models from its `config/custom_wake_words` folder to every ESPHome satellite, including Kiosk Satellite. That folder only works for microWakeWord and needs a Home Assistant restart to pick up new models. Models added under **Custom Models** work for KS-Wake, vsWakeWord, microWakeWord and openWakeWord and appear right away.
