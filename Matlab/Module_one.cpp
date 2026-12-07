#include <iostream>
#include <fstream>
#include <vector>
#include <string>
#include <cmath>      

using namespace std;

//  Constants in Module 1

const double OPEN_LEVEL  = 50.0;   // gate opens when h reaches this
const double CLOSE_LEVEL = 40.0;   /* gate closes when h reaches this; 
                                      its for the antichatter quality of the gates to protect them */

const double WAIT_TIME   = 5.0;   

//  Constants in Module 2: The hydraulic flush system

const double WATER_DENSITY    = 1000.0;  // kg/m^3
const double G                = 9.81;    // m/s^2
const double CD               = 0.6;     // discharge coefficient because in our simulation the gates are rectangular and have sharp edges.
const double GATE_AREA        = 0.05;    // m^2  
const double MESH_AREA        = 0.10;    // m^2   
const double DEBRIS_PER_LITRE = 0.0005;  // kg 
const double MESH_CAPACITY    = 5.0;     // kg of debris (mesh barrier would be fully blocked if this is reached or passed (Assumption))
const double PRESSURE_MARGIN  = 1.5;     // flush when pressure is 1.5x the clean-mesh pressure
const double FLUSH_TIME       = 10.0;    // s     how long one flush lasts 
const double PIT_CAPACITY     = 20.0;    // kg    pit is "full" at this much debris 

//  Flow through the open gate in m^3/s (Q = Cd*A*sqrt(2*g*h))

double Gate_flow(double h_mm) {
    double h = h_mm / 1000.0;                 
    return CD * GATE_AREA * sqrt(2 * G * h);
}

//  Pressure on the mesh in Pascals = static pressure + dynamic pressure.
//  Debris blocks part of the mesh, so the same flow has to squeeze through
//  a smaller free area means faster water which means more dynamic pressure.

double Mesh_pressure(double h_mm, double debris_kg) {
    double h = h_mm / 1000.0;                       
    double blocked = debris_kg / MESH_CAPACITY;     // 0 = clean, 1 = fully blocked
    if (blocked > 0.95) blocked = 0.95;             // never divide by zero
    double free_area = MESH_AREA * (1.0 - blocked); // m^2 of mesh still open
    double v = Gate_flow(h_mm) / free_area;         // water speed through the mesh
    return WATER_DENSITY * G * h + 0.5 * WATER_DENSITY * v * v;
}


//  The pressure limit: the pressure on a CLEAN mesh (zero debris) at the
//  moment the gate opens, times a safety margin.

double Pressure_max() {
    return PRESSURE_MARGIN * Mesh_pressure(OPEN_LEVEL, 0.0);
}


//  Hydraulic flush: push all debris off the mesh into the pit.
//  The & means the variables are changed directly (passed by reference).

void Hydraulic_flush(double &debris_kg, double &pit_kg) {
    pit_kg += debris_kg;
    debris_kg = 0.0;
}

int main()
{
    ifstream input("module_1_final_inputs.csv");

    if (!input)
    {
        cout << "Cannot open file!!" << endl;
        return 1;
    }

    vector<double> time;
    vector<double> height;

    string header;
    getline(input, header);

    double t, h;
    char comma;

    while (input >> t >> comma >> h)
    {
        time.push_back(t);
        height.push_back(h);
    }

    input.close();

    
    // MODULE 1: GATE LOGIC
    
    vector<int> gateState;

    bool gateOpen = false;
    bool timerStarted = false;
    double startTime = 0;

    for (int i = 0; i < height.size(); i++)
    {
        double currentHeight = height[i];
        double currentTime = time[i];

        if (currentHeight >= OPEN_LEVEL)
        {
            gateOpen = true;
            timerStarted = false;
        }
        else if (gateOpen)
        {
            if (currentHeight < CLOSE_LEVEL)
            {
                if (!timerStarted)
                {
                    startTime = currentTime;
                    timerStarted = true;
                }

                if (currentTime - startTime >= WAIT_TIME)
                {
                    gateOpen = false;
                    timerStarted = false;
                }
            }
            else
            {
                timerStarted = false;
            }
        }

        if (gateOpen)
            gateState.push_back(1);
        else
            gateState.push_back(0);
    }

    ofstream output("actuator_states.csv");

    output << "time_s,actuator_state\n";      // time in seconds now. Changed from original minutes.

    for (int i = 0; i < gateState.size(); i++)
    { 
        output << time[i] << "," << gateState[i] << endl;
    }

    output.close();

    
    // MODULE 2: HYDRAULIC FLUSH

    /* Uses the gateState list from the file sent to MATLAB. Debris only reaches the mesh
       while the gate is open because that's when water is flowing into the tunnel */
    
    double dt = 1.0;                                   // seconds per step
    if (time.size() > 1) dt = time[1] - time[0];

    double Pmax     = Pressure_max();   // the pressure limit (Pa)
    double debris   = 0.0;              // kg of trash currently stuck on the mesh
    double pit      = 0.0;              // kg of trash stored in the pit
    double flushEnd = -1.0;             // time at which the current flush finishes
    int flushCount  = 0;
    int pitAlerts   = 0;

    vector<int>    flushState;
    vector<double> debrisLog, pressureLog, pitLog;

    for (int i = 0; i < height.size(); i++)
    {
        double P = 0.0;        // pressure on the mesh this step (0 if no flow)
        int flushing = 0;

        if (time[i] < flushEnd)
        {
            // A flush is already in progress: nothing else happens this step
            flushing = 1;
        }
        else if (gateState[i] == 1)
        {
            // Water is flowing through the gate: it brings trash with it
            double litres = Gate_flow(height[i]) * 1000.0 * dt;   // m^3/s -> L this step
            debris += litres * DEBRIS_PER_LITRE;

            // Check the pressure on the mesh against the limit
            P = Mesh_pressure(height[i], debris);

            if (P > Pmax)
            {
                cout << "t = " << time[i] << " s: pressure exceeded. Hydraulic flush triggered" << endl;
                Hydraulic_flush(debris, pit);
                flushing = 1;
                flushEnd = time[i] + FLUSH_TIME;
                flushCount++;
                
                /* For this we were supposed to have an automated system in module three that sent this notification
                   to authorities (For the presentation it was supposed to be one of us) However, since we couldn't finish 
                   the module, this will suffice for now */

                if (pit >= PIT_CAPACITY)
                {
                    cout << "ALERT: debris pit is full. Authorities notified for collection." << endl;
                    pitAlerts++;
                    pit = 0.0;     
                }
            }
        }

        flushState.push_back(flushing);
        debrisLog.push_back(debris);
        pressureLog.push_back(P);
        pitLog.push_back(pit);
    }

    ofstream flushOut("../Matlab/flush_states.csv"); //Going to matlab for the last graph on tab 5
    flushOut << "time_s,flush_state,debris_kg,pressure_Pa,pressure_limit_Pa,pit_kg\n";
    for (int i = 0; i < flushState.size(); i++)
    {
        flushOut << time[i] << "," << flushState[i] << "," << debrisLog[i] << ","
                 << pressureLog[i] << "," << Pmax << "," << pitLog[i] << "\n";
    }
    flushOut.close();

    cout << "Flushes triggered: " << flushCount << ", pit alerts: " << pitAlerts << endl;
    cout << "Output file created successfully!! :)" << endl;

    return 0;
}