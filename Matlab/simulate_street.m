function output = simulate_street(p)
%SIMULATE_STREET Module 1 calculation for the Godot CSV bridge.
% The first row is the dry initial state at t=0. Later rows are the states
% after each calculation interval. The last interval may be shorter than dt
% so the timeline ends exactly at the selected storm duration.
%
% Preserves the existing (1-C_composite) inflow equation and soil model.
% Gate decisions use the depth after infiltration, BEFORE gate transfer.
% A gate opening starts a minimum-open timer which is not reset by depth.
% Surface water transfers to underground storage at a limited rate.
% Underground storage has no outlet, capacity limit or backpressure yet.

required = {'Cp', 'Cb', 'Atotal', 'bio_pct', 'I_mean', ...
    'storm_dur_min', 'dt', 'phi', 'ksat_mmhr', 'H_TRIGGER_OPEN'};
assert(isstruct(p) && isscalar(p), 'Inputs must be a scalar parameter structure.');
for k = 1:numel(required)
    name = required{k};
    assert(isfield(p, name), 'Missing input: %s', name);
    validateattributes(p.(name), {'numeric'}, {'scalar', 'real', 'finite'}, ...
        mfilename, name);
end

% Optional inputs; Godot values override these defaults.
defaults = struct('soil_depth_m', 0.5, ...
    'gate_flow_capacity_lps', 5.0, ...
    'H_TRIGGER_CLOSE', 5.0, ...
    'gate_min_open_sec', 60.0);
optional = fieldnames(defaults);
for k = 1:numel(optional)
    name = optional{k};
    if ~isfield(p, name)
        p.(name) = defaults.(name);
    end
    validateattributes(p.(name), {'numeric'}, {'scalar', 'real', 'finite'}, ...
        mfilename, name);
end

assert(p.Cp >= 0 && p.Cp <= 1, 'Cp must be between 0 and 1.');
assert(p.Cb >= 0 && p.Cb <= 1, 'Cb must be between 0 and 1.');
assert(p.Atotal > 0, 'Atotal must be positive (m^2).');
assert(p.bio_pct > 0 && p.bio_pct <= 100, ...
    'bio_pct must be greater than 0 and at most 100.');
assert(p.I_mean >= 0, 'I_mean cannot be negative.');
assert(p.storm_dur_min > 0, 'storm_dur_min must be positive.');
assert(p.dt > 0, 'dt must be positive.');
assert(p.phi > 0 && p.phi <= 1, 'phi must be greater than 0 and at most 1.');
assert(p.ksat_mmhr >= 0, 'ksat_mmhr cannot be negative.');
assert(p.soil_depth_m > 0, 'soil_depth_m must be positive.');
assert(p.H_TRIGGER_OPEN > 0, 'H_TRIGGER_OPEN must be positive.');
assert(p.H_TRIGGER_CLOSE >= 0 && p.H_TRIGGER_CLOSE < p.H_TRIGGER_OPEN, ...
    'H_TRIGGER_CLOSE must be nonnegative and smaller than H_TRIGGER_OPEN.');
assert(p.gate_flow_capacity_lps >= 0, 'gate_flow_capacity_lps cannot be negative.');
assert(p.gate_min_open_sec >= 0, 'gate_min_open_sec cannot be negative.');

storm_dur_sec = p.storm_dur_min * 60;
assert(isfinite(storm_dur_sec) && storm_dur_sec > 0, 'Invalid storm duration.');
assert(storm_dur_sec / p.dt < 1e7, 'Too many calculation steps; increase dt.');

% Append a shorter final interval when dt does not divide the duration.
time_sec = (0:p.dt:storm_dur_sec).';
if time_sec(end) < storm_dur_sec
    time_sec(end+1, 1) = storm_dur_sec;
end
num_ticks = numel(time_sec);

A_bio = p.Atotal * p.bio_pct / 100;
A_pave = p.Atotal - A_bio;
C_comp = (p.Cp * A_pave + p.Cb * A_bio) / p.Atotal;
soil_max_capacity_L = A_bio * p.soil_depth_m * p.phi * 1000;
soil_k_sat_Lps = A_bio * p.ksat_mmhr / 3600;
inflow_Lps = (1 - C_comp) * p.I_mean * p.Atotal / 3600;
assert(all(isfinite([A_bio, soil_max_capacity_L, soil_k_sat_Lps, inflow_Lps])) ...
    && A_bio > 0 && soil_max_capacity_L > 0, 'Derived model values are invalid.');

volume_in_step_liters = zeros(num_ticks, 1);
soil_vol_liters = zeros(num_ticks, 1);
soil_saturation_pct = zeros(num_ticks, 1);
surface_vol_liters = zeros(num_ticks, 1);
h_puddle_mm = zeros(num_ticks, 1);
depth_before_gate_mm = zeros(num_ticks, 1);
actuator_state = zeros(num_ticks, 1);
gate_transfer_liters = zeros(num_ticks, 1);
gate_open_elapsed_sec = zeros(num_ticks, 1);

gate_is_open = false;
gate_opened_at = NaN;

for t = 2:num_ticks
    curr_t = time_sec(t);
    step_sec = curr_t - time_sec(t-1);

    % Stage 1: keep the existing inflow convention; integrate actual interval.
    vol_step = inflow_Lps * step_sec;
    volume_in_step_liters(t) = vol_step;

    % Stage 2: surface infiltration into the available soil pore storage.
    available_soil_L = max(0, soil_max_capacity_L - soil_vol_liters(t-1));
    available_surface_L = surface_vol_liters(t-1) + vol_step;
    infiltrated_L = max(0, min([soil_k_sat_Lps * step_sec, ...
        available_soil_L, available_surface_L]));

    soil_vol_liters(t) = soil_vol_liters(t-1) + infiltrated_L;
    soil_saturation_pct(t) = 100 * soil_vol_liters(t) / soil_max_capacity_L;
    remaining_surface_L = max(0, available_surface_L - infiltrated_L);
    depth_before_gate_mm(t) = remaining_surface_L / A_bio;

    % Stage 3: threshold hysteresis and minimum-open time.
    % Timer starts ONCE on opening; high water does not reset it.
    if ~gate_is_open
        if depth_before_gate_mm(t) >= p.H_TRIGGER_OPEN
            gate_is_open = true;
            gate_opened_at = curr_t;
        end
    else
        open_elapsed = curr_t - gate_opened_at;
        time_tolerance = 16 * eps(max(1, curr_t));
        minimum_time_met = open_elapsed + time_tolerance >= p.gate_min_open_sec;
        low_enough_to_close = depth_before_gate_mm(t) <= p.H_TRIGGER_CLOSE;
        if minimum_time_met && low_enough_to_close
            gate_is_open = false;
            gate_opened_at = NaN;
        end
    end
    actuator_state(t) = double(gate_is_open);

    % Constant flow-capacity approximation, limited by available surface water.
    % This is a discrete per-step decision, not sub-step event detection.
    if gate_is_open
        gate_transfer_liters(t) = min( ...
            p.gate_flow_capacity_lps * step_sec, remaining_surface_L);
        gate_open_elapsed_sec(t) = max(0, curr_t - gate_opened_at);
    end

    surface_vol_liters(t) = max(0, remaining_surface_L - gate_transfer_liters(t));
    h_puddle_mm(t) = surface_vol_liters(t) / A_bio;
end

% Only gate bypass water enters the channel in this baseline.
channel_water_volume_liters = cumsum(gate_transfer_liters);

% The original five column names are unchanged for existing Godot scripts.
output = table(time_sec, volume_in_step_liters, soil_saturation_pct, ...
    h_puddle_mm, actuator_state, gate_transfer_liters, ...
    channel_water_volume_liters, soil_vol_liters, surface_vol_liters, ...
    depth_before_gate_mm, gate_open_elapsed_sec, ...
    'VariableNames', {'time_seconds', 'volume_in_step_liters', ...
    'soil_saturation_pct', 'surface_water_depth_mm', 'actuator_state', ...
    'gate_transfer_liters', 'channel_water_volume_liters', ...
    'soil_water_volume_liters', 'surface_water_volume_liters', ...
    'surface_water_depth_before_gate_mm', 'gate_open_elapsed_sec'});
end
