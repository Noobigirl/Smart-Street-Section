function run_model()

    folder     = fileparts(mfilename('fullpath'));     
    if isempty(folder), folder = pwd; end
    csv_out    = fullfile(folder, 'module_1_final_inputs.csv'); 
    csv_in     = fullfile(folder, 'actuator_states.csv');       
    csv_flush  = fullfile(folder, 'flush_states.csv');           
    cpp_source = fullfile(folder, 'module_one.cpp');
    cpp_exe    = fullfile(folder, 'module_one.exe');

  
    % CONSTANTS. The rest are changed by sliders.

    A_total    = 1000;    % total street area 
    dt         = 1;       % time step in seconds
    phi        = 0.40;    % soil porosity (fraction of soil volume that is empty pores)
    soil_depth = 0.5;     % depth of the bio-retention soil in meters
    theta0     = 0.30;    % An assumption of how much water was already in the soil before this new rain cycle
                          %   (fraction of soil volume). Free pore space = phi - theta0.
                          %   Lower theta0 means soil can hold more

    kexf       = 25;      % An assumption of how fast the water drains from the bio-retention soil
    H_OPEN     = 50;      % Gate thresholds
    H_CLOSE    = 40;      

    % Gate settings 
   
    gp = struct('enabled', true, ...   % true = gate really drains the puddle
                'Cd',      0.6, ...    % discharge coefficient (sharp-cornered gate)
                'A_m2',    0.05, ...   
                'H_OPEN',  H_OPEN, ...
                'H_CLOSE', H_CLOSE, ...
                'wait_s',  5);        

    % These variables are shared by all the nested functions below

    R = [];            % results WITH the gate working
    R0 = [];           % results with NO gate (reference curve only)
    cpp_msg = '';      % status text shown at the bottom of the left panel

  
    % THE GRAPHING WINDOW: slider panel on the left, tabs with graphs on the right

    fig = uifigure('Name', 'Smart Street Module 1', ...
                   'Position', [40 40 1150 680], 'Color', [0.93 0.95 0.98]);
    fig.CloseRequestFcn = @(~,~) close_app();
    panel = uipanel(fig, 'Title', 'PARAMETERS', 'Position', [10 10 340 660]);

    % add_slider(y position, [min max], starting value)

    [lCp,  sCp]  = add_slider(555, [0.70 0.95], 0.70);   % pavement runoff coefficient
    [lCb,  sCb]  = add_slider(470, [0.05 0.20], 0.10);   % bio-retention runoff coefficient
    [lPct, sPct] = add_slider(385, [1 50],      20);     % % of street that is bio-retention
    [lI,   sI]   = add_slider(300, [0 150],     100);    % rainfall intensity [mm/hr]
    [lDur, sDur] = add_slider(215, [5 90],      30);     % storm duration [min]
    [lK,   sK]   = add_slider(130, [100 300],   100);    % soil conductivity K_sat [mm/hr]
 

    tabs = uitabgroup(fig, 'Position', [360 10 780 660]);
    t1 = uitab(tabs, 'Title', 'C composite');
    t2 = uitab(tabs, 'Title', 'Inflow & Soil');
    t3 = uitab(tabs, 'Title', 'Puddle & C++ Gates');
    t4 = uitab(tabs, 'Title', 'Water Balance');
    t5 = uitab(tabs, 'Title', 'Mesh & Flush (C++)');
    axC  = uiaxes(t1, 'Position', [50 50 690 540]);
    axF  = uiaxes(t2, 'Position', [50 330 690 250]);
    axS  = uiaxes(t2, 'Position', [50 40 690 250]);
    axH  = uiaxes(t3, 'Position', [50 330 690 250]);
    axG  = uiaxes(t3, 'Position', [50 40 690 250]);
    axB1 = uiaxes(t4, 'Position', [50 50 690 540]);
    axP  = uiaxes(t5, 'Position', [50 330 690 250]);
    axD  = uiaxes(t5, 'Position', [50 40 690 250]);

    % run once at start-up
    update();      

 
    % Makes one label + one slider. Moving a slider calls update()

    function [lbl, sld] = add_slider(y, lim, val)
        lbl = uilabel(panel, 'Text', '', 'Position', [15 y+25 310 22]);
        sld = uislider(panel, 'Position', [20 y 300 3], 'Limits', lim, 'Value', val);
        sld.ValueChangedFcn = @(~,~) update();
    end



    function update()

        % read the sliders and show their values 

        Cp = sCp.Value;  Cb = sCb.Value;  pct = sPct.Value;
        I  = sI.Value;   dur = sDur.Value;  ks = sK.Value;
        lCp.Text  = sprintf('Pavement runoff coeff C_pavement: %.2f', Cp);
        lCb.Text  = sprintf('Bioretention coeff C_bioretention: %.2f', Cb);
        lPct.Text = sprintf('Bioretention area share: %.1f %%', pct);
        lI.Text   = sprintf('Rainfall intensity: %.0f mm/hr', I);
        lDur.Text = sprintf('Rain duration: %.0f min', dur);
        lK.Text   = sprintf('Soil conductivity K_sat: %.0f mm/hr', ks);

        % 2) physics: once with the gate working (R), once without it (R0).
        
        R = model(Cp, Cb, pct, I, dur, ks, A_total, dt, phi, soil_depth, theta0, kexf, gp);
        gp_off = gp;  gp_off.enabled = false;
        R0 = model(Cp, Cb, pct, I, dur, ks, A_total, dt, phi, soil_depth, theta0, kexf, gp_off);

        % graphs that only need MATLAB results

        draw_model();

        % send time (SECONDS) and puddle depth to C++

        writetable(table(R.time_s, R.h_mm, 'VariableNames', {'time_s', 'h_mm'}), csv_out);

        % delete old C++ answers so we never plot a stale file by accident
        if isfile(csv_in),    delete(csv_in);    end
        if isfile(csv_flush), delete(csv_flush); end

        cpp_msg = 'Compiling and running C++...';
        refresh_summary();
        drawnow;

        % OPTIMIZATION: compile only if the .exe is missing or older than the .cpp

        need_compile = ~isfile(cpp_exe);
        if ~need_compile
            s = dir(cpp_source);  e = dir(cpp_exe);
            need_compile = isempty(s) || e.datenum < s.datenum;
        end
        if need_compile
            compile_cmd = sprintf('g++ -O3 "%s" -o "%s"', cpp_source, cpp_exe);
            [comp_status, comp_out] = system(compile_cmd);
            if comp_status ~= 0
                set_msg(['Compilation Error: ' strtrim(comp_out)]);
                return;
            end
        end

        % run C++ from matlab folder
        
        old_folder = cd(folder);
        [status, cmdout] = system(sprintf('"%s"', cpp_exe));
        cd(old_folder);
        if status ~= 0
            set_msg(['C++ Error: ' strtrim(cmdout)]);
            return;
        end

        % read back and draw what C++ produced

        check_cpp();
        check_flush();
    end

  
    %  draw_model(): all graphs are drawn in this function:

    function draw_model()
        t = R.time_min;

        % TAB 1: composite runoff coefficient vs bio-retention surface 

        cla(axC);  hold(axC, 'on');
        patch(axC, [15 30 30 15], [0 0 1 1], [0.38 0.95 1.00], 'FaceAlpha', 0.4, 'EdgeColor', 'none');
        plot(axC, R.curve_pct, R.curve_C, 'b-', 'LineWidth', 2);
        plot(axC, sPct.Value, R.C, 'ro', 'MarkerSize', 9, 'MarkerFaceColor', 'r');
        hold(axC, 'off');
        xlim(axC, [0 50]);  ylim(axC, [0 1]);  grid(axC, 'on');
        title(axC, sprintf('C_{composite} = %.3f', R.C));
        xlabel(axC, 'Bioretention area share (%)');  ylabel(axC, 'C_{composite}');
        legend(axC, {'Realistic zone (15-30%)', 'C_{composite} curve', 'Operating point'});

        % TAB 2 (top graph) Inflow rate and max soil infiltration rate

        cla(axF);  hold(axF, 'on');
        plot(axF, t, R.inflow_Lps, 'r-',  'LineWidth', 1.5);
        plot(axF, [t(1) t(end)], [R.k_Lps R.k_Lps], 'b--', 'LineWidth', 1.5);
        plot(axF, t, R.infil_Lps, 'm-',  'LineWidth', 1.2);
        hold(axF, 'off');
        grid(axF, 'on');
        ylim(axF, [0 40]);
        title(axF, 'Inflow rate (rain) and Max infiltration rate');
        xlabel(axF, 'Time (min)');  ylabel(axF, 'Flow (L/s)');
        legend(axF, {'Inflow rate', 'Soil infiltration limit', ...
                     'Actual infiltration'}, 'Location', 'northeast');

        % TAB 2 (bottom graph): Saturation graph

        cla(axS);
        plot(axS, t, R.soil_sat, 'm-', 'LineWidth', 1.6);
        grid(axS, 'on');  ylim(axS, [0 110]);
        title(axS, 'Soil saturation (% of free pore space filled)');
        xlabel(axS, 'Time (min)');  ylabel(axS, 'Saturation (%)');

        % TAB 3 (top): puddle depth graph.

        cla(axH);  hold(axH, 'on');
        plot(axH, R0.time_min, R0.h_mm, 'k-', 'LineWidth', 1.3);
        plot(axH, t, R.h_mm, 'g-', 'LineWidth', 1.8);
        plot(axH, [t(1) t(end)], [H_OPEN H_OPEN],   'r--', 'LineWidth', 1.3);
        plot(axH, [t(1) t(end)], [H_CLOSE H_CLOSE], 'm:',  'LineWidth', 1.3);
        hold(axH, 'off');
        grid(axH, 'on');
        xlim(axH, [0 t(end)]);
        ylim(axH, [0, max(H_OPEN * 1.2, 1.1 * max([R.h_mm; R0.h_mm]))]);
        title(axH, 'Puddle depth h with time');
        xlabel(axH, 'Time (min)');  ylabel(axH, 'Depth (mm)');
        legend(axH, {'h with no gate opening', 'h with gate opening', ...
                     sprintf('Opening threshhold: %d mm', H_OPEN), sprintf('Closing threshhold: %d mm', H_CLOSE)}, ...
               'AutoUpdate', 'off', 'Location', 'northeast');
        cla(axG);
        title(axG, 'Waiting for C++ result ...');


        % TAB 4: WATER BALANCE:  Rain in - Infiltrated = Water stored in puddles
       

        cla(axB1);  hold(axB1, 'on');
        p1 = plot(axB1, t, R.in_cum - R.inf_cum, 'k-', 'LineWidth', 1.5); 
        p2 = plot(axB1, t, R.in_cum,  'r-', 'LineWidth', 1.5);           
        p3 = plot(axB1, t, R.inf_cum, 'b-', 'LineWidth', 1.5);           
        hold(axB1, 'off');  grid(axB1, 'on');
        title(axB1,'Graph of water pooling after infiltration limit: Verifying the water balance equation');
        xlabel(axB1, 'Time (min)');  ylabel(axB1, 'Cumulative volume (L)');
        legend(axB1, [p1 p2 p3], ...
            {'Water stored', 'Rain in', 'Infiltrated'}, 'Location', 'northwest');

     
    end


    %  check_cpp(): read the gate states from C++ and draws the graph for
    %  actuator states
  
    function check_cpp()
        if ~isfile(csv_in)
            set_msg('actuator_states.csv not found');
            return
        end
        T = readtable(csv_in);
        if ~ismember('actuator_state', T.Properties.VariableNames)
            set_msg('Column actuator_state not found');
            return
        end
        n = min(length(R.time_min), height(T));
        draw_gates(R.time_min(1:n), T.actuator_state(1:n));

        % Checking if the gates from MATLAB and C++ agree

        mism = sum(double(T.actuator_state(1:n)) ~= double(R.gate(1:n)));
        set_msg(sprintf('C++ graph loaded | gate mismatches MATLAB vs C++: %d | rows: %d', mism, n));
    end

    function draw_gates(t, state)
        cla(axG);
        state = double(state);
        stairs(axG, t, state, 'LineWidth', 2);
        grid(axG, 'on');
        ylim(axG, [-0.2 1.2]);
        yticks(axG, [0 1]);
        yticklabels(axG, {'CLOSED', 'OPEN'});
        xlim(axG, [0 t(end)]);
        xlabel(axG, 'Time (min)');
        ylabel(axG, 'Gate State');
        title(axG, 'Actuator State From C++');
    end


    function check_flush()
        if ~isfile(csv_flush)
            cla(axP);  cla(axD);
            title(axP, 'flush_states.csv not found');
            return
        end
        F  = readtable(csv_flush);
        tm = F.time_s / 60;                               % seconds to minutes
        n_flush = sum(diff([0; F.flush_state]) == 1);     % count 0 to 1 changes

        cla(axP);  hold(axP, 'on');
        plot(axP, tm, F.pressure_Pa, 'b-', 'LineWidth', 1.5);
        plot(axP, tm, F.pressure_limit_Pa, 'r--', 'LineWidth', 1.5);
        hold(axP, 'off');  grid(axP, 'on');
        title(axP, 'Pressure on the mesh');
        xlabel(axP, 'Time (min)');  ylabel(axP, 'Pressure (Pa)');
        legend(axP, {'Mesh pressure', 'Pressure limit'}, 'Location', 'northeast');

        cla(axD);  hold(axD, 'on');
        plot(axD, tm, F.debris_kg, 'r-', 'LineWidth', 1.5);
        plot(axD, tm, F.pit_kg, 'b-', 'LineWidth', 1.5);
        stairs(axD, tm, F.flush_state * max(1, max(F.debris_kg)), 'g:', 'LineWidth', 1.5);
        hold(axD, 'off');  grid(axD, 'on');
        title(axD, sprintf('Debris and trash on mesh, in pit and the hydraulic flush state | flushes: %d', n_flush));
        xlabel(axD, 'Time (min)');  ylabel(axD, 'Debris (kg)');
        legend(axD, {'Debris on mesh', 'Debris in pit', 'Flush State'}, 'Location', 'northeast');

        set_msg(sprintf('%s\nFlushes triggered: %d', cpp_msg, n_flush));
    end

    % Changes the status message (only redraws if the text is new)
    function set_msg(m)
        if ~strcmp(m, cpp_msg)
            cpp_msg = m;
            refresh_summary();
        end
    end

    % Text box at the bottom of the left panel
    function refresh_summary()
        
    end

    function close_app()
        delete(fig);
    end
end



function R = model(Cp, Cb, bio_pct, I, dur_min, ksat, A_total, dt, phi, soil_depth, theta0, kexf, g)

    % geometry and composite runoff coefficient 

    A_bio  = bio_pct / 100 * A_total;                 
    A_pave = A_total - A_bio;                         
    C      = (Cp * A_pave + Cb * A_bio) / A_total;    

    % water arriving at the strip using the rational method
 
    rate_Lps = C * I * A_total / 3600;

    % soil limits 
    
    cap_L = A_bio * soil_depth * max(phi - theta0, 0) * 1000;  % free pore space [L]
    k_Lps = A_bio * ksat / 3600;                               % max soak-in speed [L/s]
    x_Lps = A_bio * kexf / 3600;                               % leak into ground below [L/s]

    % time axis: storm + up to 2 h to drain 
    
    storm_s = dur_min * 60;
    time_s  = (0:dt:(storm_s + 2*3600))';
    n       = numel(time_s);

    % pre-allocate result arrays 
    
    vol_step   = zeros(n, 1);    % rain volume this step [L]
    infil_step = zeros(n, 1);    % liters soaked into soil this step
    drain_step = zeros(n, 1);    % liters drained by the gate this step
    soil_sat   = zeros(n, 1);    % % of free pore space that is full
    h_mm       = zeros(n, 1);    % puddle depth [mm]
    gate_state = false(n, 1);    % gate open (true) / closed (false)

    soil = 0;  surf = 0;         % liters in soil / liters in puddle
    gate = false;  timer_on = false;  t0 = 0;

    for k = 1:n
        t = time_s(k);

        % 1) rain only falls during the storm

        if t < storm_s, v = rate_Lps * dt; else, v = 0; end

        % 2) soil takes the SMALLEST of: speed limit, free space, water available

        on_surface = v + surf;
        infilt = max(0, min([k_Lps * dt, cap_L - soil, on_surface]));
        soil   = soil + infilt;
        remaining = on_surface - infilt;

        % water slowly leaves the bottom of the soil, freeing space again

        leak = min(soil, x_Lps * dt);
        soil = soil - leak;

        % 3) gate outflow (gate state was decided at the end of the LAST step)

        drained = 0;
        if gate
            head_m  = (remaining / A_bio) / 1000;                      % puddle depth in meters
            q_Lps   = g.Cd * g.A_m2 * sqrt(2 * 9.81 * head_m) * 1000;  % gate flow [L/s]
            drained = min(remaining, q_Lps * dt);                      % can't drain more than exists
        end

        % 4) what is left is the puddle.  
        % 1 L over 1 m^2 = 1 mm - this is the equation we use to manually
        % compute the water pooled using the h graph
        surf = remaining - drained;
        h    = surf / A_bio;

        % store this step
        vol_step(k)   = v;
        infil_step(k) = infilt;
        drain_step(k) = drained;
        if cap_L > 0, soil_sat(k) = soil / cap_L * 100; end
        h_mm(k) = h;

        % 5) gate rules for the NEXT step:
        %    open at 50mm; close only after 40mm and after waiting for 5 seconds
        if g.enabled
            if h >= g.H_OPEN
                gate = true;  timer_on = false;
            elseif gate
                if h < g.H_CLOSE
                    if ~timer_on, t0 = t; timer_on = true; end
                    if t - t0 >= g.wait_s - 1e-9
                        gate = false;  timer_on = false;
                    end
                else
                    timer_on = false;
                end
            end
        end
        gate_state(k) = gate;
    end

    % stop shortly after the puddle is gone and the gate is closed

    done = find(time_s >= storm_s & h_mm < 1e-6 & ~gate_state, 1);
    if isempty(done), last = n; else, last = min(n, done + round(120/dt)); end
    i = 1:last;

    % WATER BALANCE at every time step 

    in_cum  = cumsum(vol_step(i));      % total rain so far
    inf_cum = cumsum(infil_step(i));    % total infiltrated in so far
    drn_cum = cumsum(drain_step(i));    % total drained by gate so far
    stored  = h_mm(i) * A_bio;          % liters in the puddle now

    % pack results 

    R.time_s     = time_s(i);
    R.time_min   = time_s(i) / 60;
    R.C          = C;
    R.vol_step   = vol_step(i);
    R.inflow_Lps = vol_step(i) / dt;
    R.infil_Lps  = infil_step(i) / dt;
    R.drain_Lps  = drain_step(i) / dt;
    R.k_Lps      = k_Lps;
    R.soil_sat   = soil_sat(i);
    R.h_mm       = h_mm(i);
    R.gate       = gate_state(i);
    R.in_cum     = in_cum;   R.inf_cum = inf_cum;   R.drn_cum = drn_cum;   R.stored = stored;
    R.balance_err_L   = in_cum - inf_cum - drn_cum - stored;           % should be ~1e-9
    R.balance_err_pct = max(abs(R.balance_err_L)) / max(in_cum(end), eps) * 100;
    R.curve_pct  = (0:0.5:50)';
    R.curve_C    = Cp + (Cb - Cp) * R.curve_pct / 100;
end