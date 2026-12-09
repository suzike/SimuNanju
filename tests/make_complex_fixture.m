function [mdl, scope] = make_complex_fixture(outDir, channelCount)
%MAKE_COMPLEX_FIXTURE Build and save a discrete, closed-loop layout fixture.
%   [mdl,scope] = make_complex_fixture(outDir,N) leaves the new model loaded
%   without opening an editor. scope is its Tracking/ChannelBank subsystem.
%   N defaults to 24. For small N, cascade more tracker sections per channel
%   so the regression still exercises at least 24 sections (>=300 blocks).
%   The 256-channel upper bound keeps block positions inside the canvas.
%
%   Example (from a test function with this file on the path):
%     [mdl,scope] = make_complex_fixture(tempname,24);
%     cleanup = onCleanup(@() close_system(mdl,0));
%     before = sim(mdl);     % apply the layout under test to scope, then:
%     after = sim(mdl);
%     assert(isequal(before.tout,after.tout) && isequal(before.yout,after.yout));
%   tout is 129-by-1; yout is 129-by-N, one column per channel in port order.
%   before.logsout.getElement('probe_first').Values is the first delayed
%   state (timeseries); 'probe_last' is the last. File: outDir/[mdl '.slx'].

arguments
    outDir (1,1) string {mustBeNonzeroLengthText}
    channelCount (1,1) double {mustBeInteger,mustBePositive,mustBeLessThanOrEqual(channelCount,256)} = 24
end
outDir = char(outDir);
if ~isfolder(outDir)
    [ok,msg] = mkdir(outDir);
    if ~ok
        error('simunanju:fixture:OutputDirectory','Cannot create %s: %s',outDir,msg);
    end
end
while true
    [~,token] = fileparts(tempname(outDir));
    mdl = matlab.lang.makeValidName(['snj_fixture_' token]);
    target = fullfile(outDir,[mdl '.slx']);
    if ~isfile(target) && ~bdIsLoaded(mdl) && isempty(which(mdl))
        break
    end
end

% Explicit Model type bypasses the user's default model template. Do not
% enter the cleanup region until creation succeeds: we own this handle.
modelHandle = new_system(mdl,'Model','ErrorIfShadowed');
try
    ts = '0.03125';  % 1/32 s, exact binary sample hits including the step
    set_param(mdl,'SolverType','Fixed-step','Solver','FixedStepDiscrete', ...
        'FixedStep',ts,'StartTime','0','StopTime','4', ...
        'ReturnWorkspaceOutputs','on','SaveOutput','on','SaveFormat','Array', ...
        'OutputSaveName','yout','SaveTime','on','TimeSaveName','tout', ...
        'LimitDataPoints','off','Decimation','1','SignalLogging','on', ...
        'SignalLoggingName','logsout','DatasetSignalFormat','timeseries', ...
        'UnconnectedInputMsg','error','UnconnectedOutputMsg','error', ...
        'UnconnectedLineMsg','error','AlgebraicLoopMsg','error');

    put(mdl,'Sin','Reference',[40 45 85 75],'SineType','Time based', ...
        'TimeSource','Use simulation time','SampleTime',ts,'Amplitude','0.85', ...
        'Frequency','2.5','Phase','0.2');
    put(mdl,'Step','LoadStep',[40 125 85 155],'SampleTime',ts, ...
        'Time','1.25','Before','-0.25','After','0.5');
    tracking = put(mdl,'SubSystem','Tracking',[190 55 310 145]);
    put(mdl,'Outport','Channels',[415 93 445 107]);

    put(tracking,'Inport','Command',[30 43 60 57],'Port','1');
    put(tracking,'Inport','Trim',[30 123 60 137],'Port','2');
    scope = put(tracking,'SubSystem','ChannelBank',[150 40 275 140]);
    put(tracking,'Outport','Response',[365 83 395 97]);
    buildBank(scope,channelCount,ts);
    add_line(tracking,'Command/1','ChannelBank/1');
    add_line(tracking,'Trim/1','ChannelBank/2');
    add_line(tracking,'ChannelBank/1','Response/1');
    add_line(mdl,'Reference/1','Tracking/1');
    add_line(mdl,'LoadStep/1','Tracking/2');
    h = add_line(mdl,'Tracking/1','Channels/1');
    set_param(h,'Name','tracked_channels');

    set_param(mdl,'SimulationCommand','update');
    save_system(mdl,target);
catch err
    close_system(modelHandle,0);
    rethrow(err);
end
end

function buildBank(sys,n,ts)
depth = ceil(24/n);
rows = n*depth;
pitch = 110;
mid = 90 + floor((rows-1)*pitch/2);
packHeight = max(40,12*n);
% Intentionally reverse the two input blocks' geometric order, not their
% port numbers. Use direct lines in the bank to expose crossings and bends.
put(sys,'Inport','Command',[35 155 65 169],'Port','1');
put(sys,'Inport','Trim',[70 45 100 59],'Port','2');
put(sys,'Mux','Pack',[800 mid-packHeight/2 810 mid+packHeight/2],'Inputs',int2str(n));
put(sys,'Outport','Response',[900 mid-7 930 mid+7]);
add_line(sys,'Pack/1','Response/1');

previousChannel = '';
for c = 1:n
    drive = 'Command/1';
    trim = 'Trim/1';
    if mod(c,4) == 0
        trim = previousChannel;  % sparse coupling to the preceding tracker
    end
    for s = 1:depth
        row = (c-1)*depth + s;
        y = 40 + (row-1)*pitch;
        tag = sprintf('c%02d_s%02d',c,s);
        a = ['Drive_' tag]; b = ['Trim_' tag]; e = ['Error_' tag];
        law = ['RateLaw_' tag]; z = ['State_' tag]; next = ['Next_' tag];

        put(sys,'Gain',a,[155 y 210 y+30],'Gain',mat2str(0.75+0.25*c/n,17));
        bp = [160 y+48 215 y+78];
        if mod(row-1,4) == 0
            bp = [175 y+12 230 y+42];  % overlap Drive; ports remain distinct
        end
        put(sys,'Gain',b,bp,'Gain',mat2str((-1)^c*(0.125+0.25*c/n),17));
        put(sys,'Sum',e,[325 y+10 365 y+70],'IconShape','rectangular','Inputs','++-');
        inner = put(sys,'SubSystem',law,[435 y 525 y+55]);
        buildRateLaw(inner,0.20+0.02*mod(c+s,5),0.25+0.025*mod(c+2*s,7));
        state = put(sys,'UnitDelay',z,[465 y+70 515 y+100], ...
            'SampleTime',ts,'InitialCondition',mat2str(0.25*c/n-0.125,17));
        put(sys,'Sum',next,[640 y+20 680 y+70],'IconShape','rectangular','Inputs','++');

        % e = driveGain*u + trimGain*v - z; next = z + rateLaw(e).
        % z(k+1) = next(k). Its output branches to two distinct sum ports.
        add_line(sys,drive,[a '/1']);
        add_line(sys,trim,[b '/1']);
        add_line(sys,[a '/1'],[e '/1']);
        add_line(sys,[b '/1'],[e '/2']);
        add_line(sys,[z '/1'],[e '/3']);
        % A detour through old cable lanes, as after blocks were moved
        % without rerouting. Keep the actual port endpoints unchanged.
        h = add_line(sys,[e '/1'],[law '/1']);
        pts = get_param(h,'Points');
        bottom = min(40+rows*pitch,y+3*pitch);
        top = max(20,y-2*pitch);
        set_param(h,'Points',[pts(1,:); 390 pts(1,2); 390 bottom; 590 bottom; ...
            590 top; 415 top; 415 pts(end,2); pts(end,:)]);
        add_line(sys,[law '/1'],[next '/1']);
        add_line(sys,[z '/1'],[next '/2']);
        drive = [next '/1'];
        add_line(sys,drive,[z '/1']);

        % Name the trunk, not a branch handle returned by add_line. Log at
        % a nonvirtual source; the custom dataset key differs from the label.
        p = get_param(state,'PortHandles');
        set_param(get_param(p.Outport(1),'Line'),'Name',['delayed_' tag]);
        if row == 1 || row == rows
            probe = 'probe_first';
            if row == rows, probe = 'probe_last'; end
            set_param(p.Outport(1),'DataLogging','on','DataLoggingNameMode','Custom', ...
                'DataLoggingName',probe);
        end
    end
    add_line(sys,drive,sprintf('Pack/%d',c));
    previousChannel = drive;
end
end

function buildRateLaw(sys,limit,gain)
% A limited correction plus a small linear bypass: large errors recover
% without a hard dead zone, and small errors decay geometrically.
put(sys,'Inport','Error',[25 72 55 86]);
put(sys,'Saturate','Limit',[110 35 160 65], ...
    'LowerLimit',mat2str(-limit,17),'UpperLimit',mat2str(limit,17));
put(sys,'Gain','RateGain',[205 35 255 65],'Gain',mat2str(gain,17));
put(sys,'Gain','Leak',[205 105 255 135],'Gain','0.04');
put(sys,'Sum','Combine',[315 55 350 115],'IconShape','rectangular','Inputs','++');
put(sys,'Outport','Correction',[410 78 440 92]);
add_line(sys,'Error/1','Limit/1');       add_line(sys,'Limit/1','RateGain/1');
add_line(sys,'Error/1','Leak/1');        add_line(sys,'Leak/1','Combine/2');
add_line(sys,'RateGain/1','Combine/1');  add_line(sys,'Combine/1','Correction/1');
end

function path = put(sys,type,name,position,varargin)
% built-in/SubSystem is empty (unlike the library's prewired Subsystem).
path = [sys '/' name];
add_block(['built-in/' type],path,'Position',position,varargin{:});
end
