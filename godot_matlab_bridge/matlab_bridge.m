function matlab_bridge(exchange_dir)
% MATLAB Desktop bridge. Run once; leave running while Godot requests runs.
% Stop with Ctrl+C. Uses separate request IDs and publishes completed files.
% Both this file and simulate_street.m must be on the MATLAB path.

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
        end
    end
    pause(0.25);
end
end
