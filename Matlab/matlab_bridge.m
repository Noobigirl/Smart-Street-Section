function matlab_bridge(exchange_dir)
% MATLAB Desktop bridge. Run once; leave running while Godot requests runs.
% Stop with Ctrl+C. Uses separate request IDs and publishes completed files.
% Keep this file and simulate_street.m on the MATLAB path.
% Diagnostic plots are included below and refresh after each completed run.
% Graph failures are isolated from the CSV response sent to Godot.

if nargin < 1 || isempty(exchange_dir)
    exchange_dir = uigetdir(pwd, 'Select the MATLAB exchange folder printed by Godot');
    if isequal(exchange_dir, 0)
        return;
    end
end
assert(isfolder(exchange_dir), 'Exchange folder does not exist: %s', exchange_dir);
fprintf('Watching: %s\nStop with Ctrl+C.\n', exchange_dir);

while true
    requests = dir(fullfile(exchange_dir, 'request_*.csv'));
    for k = 1:numel(requests)
        tokens = regexp(requests(k).name, '^request_([a-f0-9]+)\.csv$', 'tokens', 'once');
        if isempty(tokens)
            continue;
        end
        id = tokens{1};
        input_path = fullfile(exchange_dir, requests(k).name);
        output_path = fullfile(exchange_dir, ['result_' id '.csv']);
        error_path = fullfile(exchange_dir, ['error_' id '.txt']);
        if isfile(output_path) || isfile(error_path)
            continue;
        end
        fprintf('Calculating request %s ...\n', id);
        try
            inputs = readtable(input_path);
            assert(height(inputs) == 1, 'Expected exactly one row of inputs.');
            p = table2struct(inputs);
            output = simulate_street(p);

            temporary_path = [output_path '.tmp'];
            writetable(output, temporary_path, 'FileType', 'text', 'Delimiter', ',');
            [ok, message] = movefile(temporary_path, output_path);
            assert(ok, 'Cannot publish results: %s', message);
            fprintf('Ready: %s (%d samples)\n', output_path, height(output));
        catch exception
            % Return the error to Godot rather than letting it wait forever.
            message = getReport(exception, 'basic', 'hyperlinks', 'off');
            temporary_error = [error_path '.tmp'];
            fid = fopen(temporary_error, 'w');
            if fid < 0
                error('Cannot write bridge error file: %s\n%s', temporary_error, message);
            end
            fprintf(fid, '%s\n', message);
            fclose(fid);
            [ok, publish_message] = movefile(temporary_error, error_path);
            assert(ok, 'Cannot publish error: %s', publish_message);
            fprintf(2, 'Request failed: %s\n', message);
            continue;
        end

        % Results have already been published successfully for Godot.
        % A graphics failure must not create an error response for this run.
        try
            plot_completed_run(exchange_dir, id);
        catch plot_error
            fprintf(2, 'Simulation succeeded, but plotting failed for %s:\n%s\n', ...
                id, getReport(plot_error, 'basic', 'hyperlinks', 'off'));
        end
    end
    pause(0.25);
end
end

function [fig, summary] = plot_completed_run(exchange_dir, request_id)
% Local diagnostics for the exact request/result pair returned to Godot.
% No hydraulic calculations are rerun here.

if nargin < 1 || isempty(exchange_dir)
    exchange_dir = uigetdir(pwd, 'Select the MATLAB exchange folder printed by Godot');
    if isequal(exchange_dir, 0)
        fig = [];
        summary = struct();
        return;
    end
end
exchange_dir = char(exchange_dir);
assert(isfolder(exchange_dir), 'Exchange folder does not exist: %s', exchange_dir);

if nargin < 2 || isempty(request_id)
    files = dir(fullfile(exchange_dir, 'result_*.csv'));
    [~, order] = sort([files.datenum], 'descend');
    request_id = '';
    for k = order
        token = regexp(files(k).name, '^result_([a-f0-9]+)\.csv$', 'tokens', 'once');
        if ~isempty(token) && isfile(fullfile(exchange_dir, ['request_' token{1} '.csv']))
            request_id = token{1};
            break;
        end
    end
    assert(~isempty(request_id), ...
        'No completed request/result pair found. Run a simulation from Godot first.');
end
request_id = char(request_id);
assert(~isempty(regexp(request_id, '^[a-f0-9]+$', 'once')), 'Invalid request ID.');

input_path = fullfile(exchange_dir, ['request_' request_id '.csv']);
result_path = fullfile(exchange_dir, ['result_' request_id '.csv']);
assert(isfile(input_path), 'Missing input snapshot: %s', input_path);
assert(isfile(result_path), 'Missing results: %s', result_path);
inputs = readtable(input_path);
assert(height(inputs) == 1, 'Expected exactly one row of Godot inputs.');
p = table2struct(inputs);
required_inputs = {'Cp','Cb','Atotal','bio_pct','I_mean','storm_dur_min', ...
    'dt','phi','ksat_mmhr','H_TRIGGER_OPEN'};
for k = 1:numel(required_inputs)
    name = required_inputs{k};
    assert(isfield(p, name), 'Missing Godot input: %s', name);
    validateattributes(p.(name), {'numeric'}, {'scalar','real','finite'}, mfilename, name);
end
assert(p.Atotal > 0 && p.bio_pct > 0 && p.bio_pct <= 100, 'Invalid catchment geometry.');
assert(p.dt > 0 && p.phi > 0 && p.H_TRIGGER_OPEN > 0, 'Invalid timestep, porosity or threshold.');
if ~isfield(p, 'soil_depth_m')
    p.soil_depth_m = 0.5;
end
validateattributes(p.soil_depth_m, {'numeric'}, {'scalar','real','finite','positive'});

r = readtable(result_path);
columns = {'time_seconds','volume_in_step_liters','soil_saturation_pct', ...
    'surface_water_depth_mm','actuator_state'};
assert(height(r) > 0, 'Result CSV is empty.');
for k = 1:numel(columns)
    name = columns{k};
    assert(ismember(name, r.Properties.VariableNames), 'Missing result column: %s', name);
    validateattributes(r.(name), {'numeric'}, {'column','real','finite'}, mfilename, name);
end
assert(all(r.time_seconds >= 0) && all(diff(r.time_seconds) > 0), ...
    'Result times must be nonnegative and strictly increasing.');
assert(all(r.volume_in_step_liters >= 0) && all(r.surface_water_depth_mm >= 0), ...
    'Result volumes and depths must be nonnegative.');
assert(all(ismember(r.actuator_state, [0 1])), 'Gate states must be zero or one.');

t = r.time_seconds / 60;
c_comp = p.Cp * (1 - p.bio_pct / 100) + p.Cb * p.bio_pct / 100;
gate_open = r.actuator_state == 1;
gate_starts = find(diff([false; gate_open]) == 1);
first_surface = find(r.surface_water_depth_mm > 1e-8, 1);
first_saturated = find(r.soil_saturation_pct >= 100 - 1e-8, 1);

summary = struct();
summary.request_id = request_id;
summary.input_file = input_path;
summary.result_file = result_path;
summary.inputs = p;
summary.composite_coefficient = c_comp;
summary.max_surface_depth_mm = max(r.surface_water_depth_mm);
summary.max_soil_saturation_pct = max(r.soil_saturation_pct);
summary.gate_openings = numel(gate_starts);
summary.first_surface_time_seconds = NaN;
summary.first_saturation_time_seconds = NaN;
if ~isempty(first_surface)
    summary.first_surface_time_seconds = r.time_seconds(first_surface);
end
if ~isempty(first_saturated)
    summary.first_saturation_time_seconds = r.time_seconds(first_saturated);
end

if isempty(first_surface)
    surface_message = 'No surface water in exported samples.';
else
    surface_message = sprintf('Surface water first appears at %.3f min; peak %.6g mm.', ...
        t(first_surface), summary.max_surface_depth_mm);
end
if isempty(gate_starts)
    gate_message = 'Gate never opens.';
else
    gate_message = sprintf('Gate opens %d time(s); first opening %.3f min.', ...
        numel(gate_starts), t(gate_starts(1)));
end
if isempty(first_saturated)
    saturation_message = 'Soil does not reach 100% saturation.';
else
    saturation_message = sprintf('Soil first reaches 100%% at %.3f min.', t(first_saturated));
end

fprintf('\n=== Godot run %s ===\n', request_id);
fprintf('Inputs:  %s\nResults: %s\n', input_path, result_path);
disp(inputs);
fprintf('C_composite = %.6f\n', c_comp);
fprintf('Rain duration %.3f min; exported timeline ends %.3f min.\n', p.storm_dur_min, t(end));
fprintf('Peak soil saturation: %.6g%%\n', summary.max_soil_saturation_pct);
fprintf('%s\n%s\n%s\n', surface_message, saturation_message, gate_message);
fprintf(['Depth is exported AFTER gate drainage. Instantaneous drainage can hide the\n' ...
    'trigger depth at an opening sample. Soil can pond before 100%% saturation\n' ...
    'if inflow exceeds the infiltration rate.\n\n']);

% Reuse one diagnostic window across automatic calls from the listener.
delete(findall(groot, 'Type', 'figure', 'Tag', 'GodotStreetRunPlots'));
screen = get(groot, 'ScreenSize');
fig_w = min(1250, round(screen(3) * 0.9));
fig_h = min(850, round(screen(4) * 0.85));
fig = uifigure('Name', ['Godot simulation - ' request_id], ...
    'Tag', 'GodotStreetRunPlots', 'Position', ...
    [max(1, round((screen(3)-fig_w)/2)), max(1, round((screen(4)-fig_h)/2)), fig_w, fig_h]);
layout = uigridlayout(fig, [2 1]);
layout.RowHeight = {100, '1x'};
header = uilabel(layout, 'WordWrap', 'on', 'FontWeight', 'bold');
header.Layout.Row = 1;
header.Text = sprintf(['Run: %s\n%s\nPeak soil saturation: %.3f%%. %s\n' ...
    'Rain: %.3f min | Timeline: %.3f min | C_composite: %.4f'], ...
    request_id, surface_message, summary.max_soil_saturation_pct, gate_message, ...
    p.storm_dur_min, t(end), c_comp);
tabs = uitabgroup(layout);
tabs.Layout.Row = 2;

% Tab 1: original composite-coefficient curve, with the current operating point.
tab = uitab(tabs, 'Title', 'Composite runoff');
axes_list = create_axes(tab, 1);
ax = axes_list(1);
share = linspace(0, max(50, p.bio_pct), 201);
curve = p.Cp .* (1-share/100) + p.Cb .* share/100;
plot(ax, share, curve, 'b-', 'LineWidth', 2);
hold(ax, 'on');
plot(ax, p.bio_pct, c_comp, 'ro', 'MarkerFaceColor', 'r', 'MarkerSize', 9);
hold(ax, 'off');
grid(ax, 'on');
xlim(ax, [0 max(50, p.bio_pct)]);
ylim(ax, [0 1]);
xlabel(ax, 'Bioretention area share (%)');
ylabel(ax, 'Composite runoff coefficient');
title(ax, sprintf('C_{composite} = %.4f | Total area = %.6g m^2', c_comp, p.Atotal));
legend(ax, {'Composite coefficient curve', 'Godot operating point'}, 'Location', 'best');

% Tab 2: the same cumulative inflow / per-step volume and soil graphs as Module 1.
tab = uitab(tabs, 'Title', 'Inflow and soil saturation');
axes_list = create_axes(tab, 2);
ax = axes_list(1);
yyaxis(ax, 'left');
plot(ax, t, cumsum(r.volume_in_step_liters), 'b-', 'LineWidth', 1.6);
ylabel(ax, 'Cumulative model inflow (L)');
yyaxis(ax, 'right');
stairs(ax, t, r.volume_in_step_liters, 'r--', 'LineWidth', 1.2);
ylabel(ax, sprintf('Volume per step (L; dt = %.6g s)', p.dt));
title(ax, 'Stage 1: exported model inflow');
format_time_axis(ax, t, p.storm_dur_min);

ax = axes_list(2);
plot(ax, t, r.soil_saturation_pct, 'm-', 'LineWidth', 1.6);
yline(ax, 100, 'k--', '100% saturation');
ylabel(ax, 'Soil saturation (%)');
ylim(ax, [0 max(115, max(r.soil_saturation_pct)*1.1)]);
title(ax, sprintf('Stage 2: soil storage | Depth %.6g m | Porosity %.4g', p.soil_depth_m, p.phi));
format_time_axis(ax, t, p.storm_dur_min);

% Tab 3: use stairs to match Godot's latest-sample playback (no interpolation).
tab = uitab(tabs, 'Title', 'Surface water and gate');
axes_list = create_axes(tab, 2);
ax = axes_list(1);
stairs(ax, t, r.surface_water_depth_mm, 'Color', [0 0.5 0.25], 'LineWidth', 1.6);
yline(ax, p.H_TRIGGER_OPEN, 'r--', sprintf('Gate threshold: %.6g mm', p.H_TRIGGER_OPEN));
ylabel(ax, 'Surface depth (mm)');
ylim(ax, [0 max(p.H_TRIGGER_OPEN, summary.max_surface_depth_mm)*1.15]);
title(ax, sprintf('Stage 2: surface depth AFTER gate drainage | Peak %.6g mm', summary.max_surface_depth_mm));
format_time_axis(ax, t, p.storm_dur_min);

ax = axes_list(2);
stairs(ax, t, r.actuator_state, 'Color', [0.5 0 0.5], 'LineWidth', 1.6);
yticks(ax, [0 1]);
yticklabels(ax, {'CLOSED', 'OPEN'});
ylim(ax, [-0.2 1.2]);
ylabel(ax, 'Gate state');
title(ax, ['Stage 3: ' gate_message]);
format_time_axis(ax, t, p.storm_dur_min);

% Tab 4: exact input snapshot and numerical outputs for inspection.
tab = uitab(tabs, 'Title', 'Inputs and samples');
grid_layout = uigridlayout(tab, [2 1]);
grid_layout.RowHeight = {135, '1x'};
input_view = uitable(grid_layout, 'Data', inputs);
input_view.Layout.Row = 1;
input_view.ColumnEditable = false(1, width_of_table(inputs));
result_view = uitable(grid_layout, 'Data', r);
result_view.Layout.Row = 2;
result_view.ColumnEditable = false(1, width_of_table(r));
drawnow;
end

function axes_list = create_axes(parent, count)
layout = uigridlayout(parent, [count 1]);
layout.RowHeight = repmat({'1x'}, 1, count);
axes_list = gobjects(count, 1);
for k = 1:count
    axes_list(k) = uiaxes(layout);
    axes_list(k).Layout.Row = k;
end
end

function format_time_axis(ax, t, rain_end)
grid(ax, 'on');
xlabel(ax, 'Simulation time (minutes)');
xline(ax, rain_end, 'k:', 'Rain ends (model)', 'HandleVisibility', 'off');
xlim(ax, [0 max(t(end), 1/60)]);
end

function count = width_of_table(value)
% Avoid collision with the local window-width variable in the main function.
count = size(value, 2);
end
