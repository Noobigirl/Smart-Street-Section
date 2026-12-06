function output = simulate_street(p)
% Calculate the uploaded Module 1 model from a Godot parameter snapshot.
% Areas are always read from p; no GUI limits or area defaults are applied.
% Optional input p.soil_depth_m defaults to the original model's 0.5 metres.
% Original equations, timestep convention and instantaneous gate drainage
% are retained deliberately for the first connection test.

required = {'Cp', 'Cb', 'Atotal', 'bio_pct', 'I_mean', ...
    'storm_dur_min', 'dt', 'phi', 'ksat_mmhr', 'H_TRIGGER_OPEN'};
for k = 1:numel(required)
    name = required{k};
    assert(isfield(p, name), 'Missing input: %s', name);
    validateattributes(p.(name), {'numeric'}, {'scalar', 'real', 'finite'}, ...
        mfilename, name);
end
if ~isfield(p, 'soil_depth_m')
    p.soil_depth_m = 0.5;
end
validateattributes(p.soil_depth_m, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, 'soil_depth_m');
assert(p.Cp >= 0 && p.Cp <= 1, 'Cp must be between 0 and 1.');
assert(p.Cb >= 0 && p.Cb <= 1, 'Cb must be between 0 and 1.');
assert(p.Atotal > 0, 'Atotal must be positive (m^2).');
assert(p.bio_pct > 0 && p.bio_pct <= 100, 'bio_pct must be greater than 0 and at most 100.');
assert(p.I_mean >= 0, 'I_mean cannot be negative.');
assert(p.storm_dur_min > 0, 'storm_dur_min must be positive.');
assert(p.dt > 0, 'dt must be positive.');
assert(p.phi > 0 && p.phi <= 1, 'phi must be greater than 0 and at most 1.');
assert(p.ksat_mmhr >= 0, 'ksat_mmhr cannot be negative.');
assert(p.H_TRIGGER_OPEN > 0, 'H_TRIGGER_OPEN must be positive.');
assert(p.storm_dur_min * 60 * 1.8 / p.dt < 1e7, ...
    'Too many calculation steps; increase dt.');

Cp = p.Cp;
Cb = p.Cb;
Atotal = p.Atotal;
bio_pct = p.bio_pct;
I_mean = p.I_mean;
storm_dur_min = p.storm_dur_min;
dt = p.dt;
phi = p.phi;
ksat_mmhr = p.ksat_mmhr;
H_TRIGGER_OPEN = p.H_TRIGGER_OPEN;
cooldown_dur_sec = 60;

A_bio_curr = (bio_pct / 100) * Atotal;
A_pave_curr = Atotal - A_bio_curr;
C_comp_curr = (Cp * A_pave_curr + Cb * A_bio_curr) / Atotal;

storm_dur_sec = storm_dur_min * 60;
total_sim_sec = storm_dur_sec * 1.8;
time_sec = 0:dt:total_sim_sec;
num_ticks = length(time_sec);

soil_depth_m = p.soil_depth_m; 
soil_max_capacity_L = A_bio_curr * soil_depth_m * phi * 1000;
soil_k_sat_Lps = (A_bio_curr * ksat_mmhr) / 3600;

volume_in_step_liters = zeros(1, num_ticks);
cum_rain_volume_L     = zeros(1, num_ticks);
soil_vol_liters       = zeros(1, num_ticks);
soil_saturation_pct   = zeros(1, num_ticks);
surface_vol_liters    = zeros(1, num_ticks);
h_puddle_mm           = zeros(1, num_ticks);
actuator_state        = zeros(1, num_ticks);

cooldown_timer = 0;

for t = 1:num_ticks
    curr_t = time_sec(t);

    % --- STAGE 1: Overland Runoff Generation ---
    if curr_t <= storm_dur_sec
        vol_step = ((1 - C_comp_curr) * I_mean * Atotal / 3600) * dt;
    else
        vol_step = 0;
    end
    volume_in_step_liters(t) = vol_step;

    if t == 1
        cum_rain_volume_L(t) = vol_step;
    else
        cum_rain_volume_L(t) = cum_rain_volume_L(t-1) + vol_step;
    end

    % --- STAGE 2: Bio-Retention Soil Mass Balance & Infiltration ---
    if t == 1
        prev_soil_vol = 0;
        prev_surface_vol = 0;
    else
        prev_soil_vol = soil_vol_liters(t-1);
        prev_surface_vol = surface_vol_liters(t-1);
    end

    avail_soil_cap = max(0, soil_max_capacity_L - prev_soil_vol);
    max_infilt_rate = soil_k_sat_Lps * dt;
    water_on_surface = vol_step + prev_surface_vol;

    vol_infilt = min([max_infilt_rate, avail_soil_cap, water_on_surface]);
    vol_infilt = max(0, vol_infilt);

    curr_soil_vol = prev_soil_vol + vol_infilt;
    soil_vol_liters(t) = curr_soil_vol;
    soil_saturation_pct(t) = (curr_soil_vol / soil_max_capacity_L) * 100;

    rem_surface_vol = water_on_surface - vol_infilt;
    raw_h_mm = rem_surface_vol / A_bio_curr;

    % --- STAGE 3: Actuator Decision Logic ---
    if raw_h_mm >= H_TRIGGER_OPEN
        act_state = 1;
        cooldown_timer = cooldown_dur_sec;
    else
        if cooldown_timer > 0
            act_state = 1;
            cooldown_timer = cooldown_timer - dt;
        else
            act_state = 0;
        end
    end
    actuator_state(t) = act_state;

    if act_state == 1
        surface_vol_liters(t) = 0;
        h_puddle_mm(t) = 0;
    else
        surface_vol_liters(t) = rem_surface_vol;
        h_puddle_mm(t) = raw_h_mm;
    end
end


output = table(time_sec(:), volume_in_step_liters(:), ...
    soil_saturation_pct(:), h_puddle_mm(:), actuator_state(:), ...
    'VariableNames', {'time_seconds', 'volume_in_step_liters', ...
    'soil_saturation_pct', 'surface_water_depth_mm', 'actuator_state'});
end
