# Godot to MATLAB CSV connection

This connects Godot 4 to MATLAB Desktop on the same computer using a shared local folder. MATLAB reads current Godot parameters, calculates the uploaded Module 1 model, and publishes a timeline for Godot to load. MATLAB does not need to run in real time with the scene.

## Included files

- `MatlabBridge.gd`: Godot autoload that exports a parameter snapshot, waits without blocking the main thread, and loads the matching result CSV.
- `matlab_bridge.m`: MATLAB function that watches for requests and publishes completed results or error messages.
- `simulate_street.m`: calculation function extracted from the uploaded `Module_1_variables(1).m`. It has no MATLAB GUI dependencies.

Keep your original MATLAB GUI file as your reference. The two new MATLAB files work together separately. Editing the original GUI's equations later will not automatically update `simulate_street.m`; the GUI and bridge should eventually use one shared calculation function.

## 1. Add the Godot autoload

Copy `MatlabBridge.gd` into your Godot project. Open Project Settings and add it as an autoload named **MatlabBridge**, after **SimulationManager**. Do not replace your existing SimulationManager or RainManager.

Start the project once. Godot creates an exchange folder and prints its full path:

```text
MATLAB exchange folder: .../matlab_bridge
```

Keep that exact path. It is a folder on YOUR computer, not a path from this downloaded archive.

## 2. Start the MATLAB listener

Place `matlab_bridge.m` and `simulate_street.m` together in a folder and make it MATLAB's Current Folder, or add that folder to the MATLAB path.

In the MATLAB Command Window, run:

```matlab
matlab_bridge('PASTE_THE_EXCHANGE_FOLDER_PRINTED_BY_GODOT')
```

Alternatively run `matlab_bridge` without arguments and select the exchange folder in the folder picker.

Leave this function running while using Godot. It occupies the MATLAB session until you press Ctrl+C. Do not also run the old GUI for this connection test. MATLAB Online does not directly share your desktop Godot folder; these instructions require MATLAB Desktop with access to the same folder.

## 3. Connect your Godot button

In your existing menu controller, replace the old Start Rain button callback with:

```gdscript
func _on_start_rain_pressed() -> void:
    MatlabBridge.request_simulation()
```

Connect this callback to the button's `pressed` signal. Use your actual callback name if it differs. Disconnect any older callback that also starts rainfall immediately.

Merge these signal connections into your menu controller's existing `_ready()` function (do not create a second `_ready()`):

```gdscript
func _ready() -> void:
    MatlabBridge.simulation_loaded.connect(_on_matlab_loaded)
    MatlabBridge.simulation_failed.connect(_on_matlab_failed)


func _on_matlab_loaded() -> void:
    print("Samples returned: ", MatlabBridge.timeline.size())
    print("Inputs used: ", MatlabBridge.run_parameters)
    print("First sample: ", MatlabBridge.timeline[0])


func _on_matlab_failed(message: String) -> void:
    print("Simulation failed: ", message)
```

The autoload also prints successes and errors, so these menu callbacks are optional for the initial test. A second request is rejected while one is pending. The default timeout is 120 seconds; after a timeout, start/fix MATLAB and press the button again.

## 4. Verify the round trip

1. Run Godot and start the MATLAB listener against its printed folder.
2. Select your current area, bioretention share and other inputs in Godot.
3. Press Start Rain / Run Simulation.
4. MATLAB prints `Calculating request ...` and then `Ready: ...`.
5. Godot prints `MATLAB timeline loaded: ... samples.`
6. Change an input and request another run. Check `MatlabBridge.run_parameters` to confirm the new values were used.

This completes the connection. It does not yet play the timeline or animate the gate/water. Connect those next to a common playback clock, using the timeline returned here. Rain should start with timeline playback, after the results are loaded.

## Inputs

The required input keys are:

```text
Cp, Cb, Atotal, bio_pct, I_mean, storm_dur_min,
dt, phi, ksat_mmhr, H_TRIGGER_OPEN
```

- `Atotal` (m²) and `bio_pct` (percentage from 0 to 100) ALWAYS come from `SimulationManager.parameters`. No old area values or MATLAB GUI slider limits are used.
- All entries in the parameter dictionary must be finite numbers.
- `Atotal` must be positive, and `bio_pct` must be greater than zero, since this model divides by bioretention area/capacity.
- Other basic physical ranges are checked in `simulate_street.m`, with errors returned to Godot.
- Each run uses a snapshot. Changing a menu setting after submitting a request does not change that run. Submit another request to use the new settings.

### Soil depth later

When ready, add a numeric entry to the existing dictionary in SimulationManager:

```gdscript
"soil_depth_m": 0.5,
```

Replace `0.5` with the actual depth in metres. The exporter includes it automatically, and MATLAB uses it to calculate soil capacity. If omitted, MATLAB uses the original model's 0.5 m. There is no need to add a slider unless you want runtime editing.

## Returned data

`MatlabBridge.timeline` is an array of dictionaries, one for each timestamp. Every row has the original output CSV columns:

| Column | Units / meaning |
| --- | --- |
| `time_seconds` | Simulation seconds |
| `volume_in_step_liters` | Model inflow during that calculation step, litres |
| `soil_saturation_pct` | Soil water as a percentage of maximum pore storage |
| `surface_water_depth_mm` | Surface depth AFTER the gate action, millimetres |
| `actuator_state` | Closed = 0, open = 1 |

`MatlabBridge.run_parameters` holds the input snapshot that generated this timeline. `MatlabBridge.is_waiting` reports whether a request is pending. The bridge does not replace your existing `SimulationManager.results`, which currently contains your composite coefficient.

Request and result filenames include a unique ID. Temporary files are renamed only after writing finishes, so a partially written CSV is not loaded and an old result is not mistaken for a new run. Files are retained for inspection; you can delete old files from the exchange folder when neither application is processing a request.

## Model behavior preserved for this connection test

The original simulation loop is retained, apart from reading optional soil depth from the input structure. In particular:

- The inflow equation still uses `(1 - C_comp_curr)`.
- A full calculation step is still applied at timestamp zero; the initial row is not an untouched initial state.
- Rain is still applied when `curr_t <= storm_dur_sec`, using the original discrete sampling convention.
- Opening the gate still removes all remaining surface water instantly; the returned depth at that step is zero.
- Soil starts dry and has no separate soil drainage model.
- The total simulated duration remains 1.8 times the storm duration, and the cooldown remains 60 seconds.
- Underground channel storage is not calculated yet. It requires an additional model/output before a channel volume can drive the water shader.

These choices let us test the connection against the existing model before changing its hydraulic behavior. For meaningful initial-state playback and exact rainfall-duration accounting, the timestep convention should be reviewed next in the shared calculation function.

## Validation performed

- Imported and executed the bridge in headless Godot 4.7.2.
- Exercised CSV export/loading with simulated MATLAB responses, including changed area values, optional soil depth, request matching, input snapshots, the busy guard, malformed output, MATLAB error reporting and timeout handling.
- Compared the extracted MATLAB simulation loop to the uploaded source; only the soil-depth source was changed.
- MATLAB is not installed in the preparation environment. The MATLAB listener and numerical function still need the first real run in your local MATLAB Desktop session.

## API references

- [Godot FileAccess](https://docs.godotengine.org/en/stable/classes/class_fileaccess.html)
- [Godot DirAccess](https://docs.godotengine.org/en/stable/classes/class_diraccess.html)
- [MATLAB readtable](https://www.mathworks.com/help/matlab/ref/readtable.html)
- [MATLAB writetable](https://www.mathworks.com/help/matlab/ref/writetable.html)
