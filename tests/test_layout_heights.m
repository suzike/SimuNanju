function evidence = test_layout_heights(outDir)
%TEST_LAYOUT_HEIGHTS Public, saved/reopened R2023b height-fit regression.
% e = test_layout_heights() cleans its own temp files. Supply an output
% directory to keep both source fixtures, accepted SLXs and measurements.json
% in a NEW child directory. No base-workspace variables or open editors needed.
keep = nargin>0;
if keep
    if ~isfolder(outDir), [ok,msg]=mkdir(outDir); assert(ok,'%s',msg); end
    folder = tempname(outDir);
else
    folder = tempname;
end
[ok,msg,id] = mkdir(folder); assert(ok && isempty(id),'%s',msg);
if ~keep, cleanup = onCleanup(@() rmdir(folder,'s')); end %#ok<NASGU>
evidence = exercise(folder);
if keep
    evidence.folder = folder; f = fopen(fullfile(folder,'measurements.json'),'wt','n','UTF-8'); assert(f>=0);
    closeFile = onCleanup(@() fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(evidence,'PrettyPrint',true));
end
end

function evidence = exercise(folder)
% Extend a fresh, public closed-loop fixture, not a private helper, existing
% benchmark SLX, or synthetic metric struct. The new layer is in the observed
% output path: 24 tracking channels -> bus -> 4 five-input subsystems.
[mdl,~] = make_complex_fixture(folder,24); h = get_param(mdl,'Handle');
sourceGuard = onCleanup(@() close_system(h,0)); %#ok<NASGU>
scope = installLayer(mdl); sourceFile = get_param(h,'FileName');
set_param(mdl,'SaveFormat','Dataset','SimulationCommand','update'); save_system(h,sourceFile);
% Make a second, independent SOURCE before introducing either defect. One
% tests the splitter; the other must resize a RECEIVER while the splitter is fixed.
[~,token] = fileparts(tempname(folder)); other = ['snj_rx_' token(end-9:end)];
assert(~bdIsLoaded(other) && isempty(which(other))); otherFile = fullfile(folder,[other '.slx']);
[ok,msg] = copyfile(sourceFile,otherFile); assert(ok,'%s',msg);
rx = load_system(otherFile); receiverGuard = onCleanup(@() close_system(rx,0)); %#ok<NASGU>
otherScope = [other '/HeightBank'];
compress(scope,'SelectFields','Outport',15); save_system(h,sourceFile);
compress(otherScope,'Group02','Inport',15); save_system(rx,otherFile);

% Disabled: no other strategy, fallback or style-only candidate can mask a resize.
a = runCase(scope,"height-fit",false,"SelectFields",strings(0,1),'Outport',folder);
b = runCase(scope,"height-fit",true,"SelectFields",strings(0,1),'Outport',folder);
c = runCase(otherScope,"refine-height-fit",false,"Group02","Group02",'Inport',folder);
d = runCase(otherScope,"refine-height-fit",true,"Group02","Group02",'Inport',folder);
% A separate >4-port case: eligible rectangular Sum, no masked/library link.
s = runCase([scope '/Group01'],"height-fit",true,"Weighted","Weighted",'Inport',folder);
evidence = struct('release',version('-release'),'cases',[a b c d s]);
end

function scope = installLayer(mdl)
N = 24; pitch = 40; names = arrayfun(@(j) sprintf('field%02d',j),1:N,'UniformOutput',false);
put(mdl,'Demux','VectorSplit',[490 250 500 610],'Outputs',num2str(N));
put(mdl,'BusCreator','Telemetry',[625 250 635 610],'Inputs',num2str(N));
for j=1:N
    line = add_line(mdl,sprintf('VectorSplit/%d',j),sprintf('Telemetry/%d',j)); set_param(line,'Name',names{j});
end
add_line(mdl,'Tracking/1','VectorSplit/1','autorouting','on');
scope = put(mdl,'SubSystem','HeightBank',[755 360 860 500]);
selector = put(scope,'BusSelector','SelectFields',[250 100 260 100+N*pitch], ...
    'OutputSignals',strjoin(names,','));
p = get_param(selector,'PortHandles'); assert(numel(p.Outport)==N); rows = pinY(p.Outport);
center = pinY(p.Inport); put(scope,'Inport','Payload',[45 center-7 75 center+7]);
add_line(scope,'Payload/1','SelectFields/1');
for k=1:4
    idx = 6*(k-1)+(1:5); wanted = rows(idx); g = sprintf('Group%02d',k); out = sprintf('Readout%d',k);
    top = round(median(wanted)-5*pitch/2); normal = [535 top 650 top+5*pitch];
    group = put(scope,'SubSystem',g,normal); buildGroup(group,k==1);
    % Creating internal port blocks can change their parent's icon. Set its
    % final rectangle AFTER creating the pins, then use its measured centre.
    set_param(group,'Position',normal); ph = get_param(group,'PortHandles');
    dy = round(median(wanted(:)-pinY(ph.Inport))); set_param(group,'Position',normal+[0 dy 0 dy]);
    y = pinY(ph.Outport); put(scope,'Outport',out,[805 y-7 835 y+7],'Port',num2str(k));
    for j=1:5, add_line(scope,sprintf('SelectFields/%d',idx(j)),sprintf('%s/%d',g,j)); end
    add_line(scope,[g '/1'],[out '/1']);
    % A real monitored-bus spacer row leaves 40 px between adjacent icons.
    j = idx(end)+1; y = rows(j); tap = sprintf('Unused%d',k);
    put(scope,'Terminator',tap,[535 y-7 555 y+7]); add_line(scope,sprintf('SelectFields/%d',j),[tap '/1']);
end
put(mdl,'Mux','Readouts',[955 365 965 485],'Inputs','4');
put(mdl,'Outport','Diagnostics',[1040 420 1070 434],'Port','2');
add_line(mdl,'Telemetry/1','HeightBank/1','autorouting','on');
for k=1:4, add_line(mdl,sprintf('HeightBank/%d',k),sprintf('Readouts/%d',k),'autorouting','on'); end
add_line(mdl,'Readouts/1','Diagnostics/1');
end

function buildGroup(g,smallSum)
sumBlock = put(g,'Sum','Weighted',[265 80 305 280],'IconShape','rectangular','Inputs','+-+-+');
p = get_param(sumBlock,'PortHandles'); targets = pinY(p.Inport);
for j=1:5
    nm = sprintf('u%d',j); y = targets(j); put(g,'Inport',nm,[45 y-7 75 y+7],'Port',num2str(j));
    add_line(g,[nm '/1'],sprintf('Weighted/%d',j));
end
y = pinY(p.Outport); put(g,'Outport','Value',[405 y-7 435 y+7]); add_line(g,'Weighted/1','Value/1');
if smallSum, compress(g,'Weighted','Inport',15); end
end

function compress(scope,name,side,pitch)
% Force a *real* mismatch. Every bent wire is a shortest Manhattan dogleg
% between its actual tips, not a decorative detour that a no-resize pass could remove.
b = [scope '/' name]; ph = get_param(b,'PortHandles'); pins = ph.(side); old = double(get_param(b,'Position'));
height = pitch*numel(pins); top = round((old(2)+old(4)-height)/2);
set_param(b,'Position',[old(1) top old(3) top+height]);
for pin = reshape(pins,1,[])
    h = get_param(pin,'Line'); pts = double(get_param(h,'Points')); a = pts(1,:); z = pts(end,:);
    if a(2)==z(2), continue; end
    x = 5*round((a(1)+z(1))/10); set_param(h,'Points',[a;x a(2);x z(2);z]);
end
end

function e = runCase(scope,mode,enabled,target,selection,side,folder)
mdl = bdroot(scope); file = get_param(mdl,'FileName'); checksum = Simulink.getFileChecksum(file);
ref = samples(mdl); [sig,geo] = simunanju.layout.diagramSignature(scope);
base = simunanju.metrics.layoutMetrics(scope); before = measure(scope,base,sig,geo,target,side);
assert(before.bends>0 && before.pinError>0,'Fixture does not exercise a real pin-row mismatch.');
args = {'Strategies',mode,'OptimizeBlockHeights',enabled,'OpenPreview',false,'OutputDir',folder};
if ~isempty(selection), args = [args,{'Selection',selection}]; end
r = simunanju.previewLayout(scope,args{:});
assert(numel(r.trials)==1 && strcmp(r.trials.strategy,mode) && isempty(r.trials.errorId), ...
    'Unexpected trial/error for %s: %s',mode,strjoin({r.trials.reason},'; '));
assert(~r.cancelled); published = ''; compared = 'source';
if enabled
    assert(r.accepted && isfile(r.file) && strcmp(r.strategy,mode),'%s rejected: %s',mode,r.trials.reason);
    published = r.file; [~,copy] = fileparts(published); assert(~strcmp(mdl,copy) && ~bdIsLoaded(copy));
    h = load_system(published); guard = onCleanup(@() close_system(h,0)); %#ok<NASGU>
    [s,g] = simunanju.layout.diagramSignature(r.previewScope); q = simunanju.metrics.layoutMetrics(r.previewScope);
    assert(isequaln(s,sig),'Reopened copy changed a block, numbered endpoint, parameter or signal property.');
    [pass,reason] = simunanju.metrics.qualityGate(base,q); assert(pass,'Reopened copy: %s',reason);
    after = measure(r.previewScope,q,s,g,target,side);
    assert(after.height~=before.height && after.pinError<before.pinError && after.bends<before.bends, ...
        '%s: the designated pin bank must resize AND remove actual bends.',mode);
    assert(after.lines==before.lines && after.connections==before.connections && ...
        q.numBends==r.metrics.numBends && base.numBends==r.baseline.numBends);
    a = geo.positions; b = g.positions; assert(isequal(a(:,[1 3]),b(:,[1 3])));
    if ~isempty(selection)
        fixed = ~ismember(before.blockNames,selection); assert(isequal(a(fixed,:),b(fixed,:)),'An unselected block moved.');
    end
    test = samples(copy); compared = 'reloaded preview';
else
    assert(~r.accepted && isempty(r.file),'A disabled height-only trial must not publish a model.');
    [s,g] = simunanju.layout.diagramSignature(scope);
    after = measure(scope,simunanju.metrics.layoutMetrics(scope),s,g,target,side); test = samples(mdl);
    assert(isequaln(after,before),'Disabled height fitting changed source dimensions, wires or bends.');
end
[s,g] = simunanju.layout.diagramSignature(scope);
assert(strcmp(get_param(mdl,'Dirty'),'off') && strcmp(checksum,Simulink.getFileChecksum(file)) && ...
    isequaln(sig,s) && isequaln(geo,g),'Source SLX or live source changed.');
assert(isequal(ref.t,test.t) && isequal(size(ref.v),size(test.v)) && isequal(ref.probeNames,test.probeNames));
err = max(abs(ref.v(:)-test.v(:))); assert(err<=1e-12,'Output or probe mismatch: %.17g',err);
e = struct('strategy',char(mode),'enabled',enabled,'accepted',r.accepted,'reason',r.trials.reason, ...
    'target',char(target),'source',file,'previewFile',published,'before',before,'after',after, ...
    'comparedWith',compared,'timeSteps',numel(ref.t),'scalarSamples',numel(ref.v),'maxAbsError',err, ...
    'sourceUnchanged',true,'connectionsUnchanged',true);
fprintf('%s enabled=%d %s: bends %d -> %d, height %d -> %d, wires %d -> %d, pin error %g -> %g; %d samples, max delta %.3g (%s).\n', ...
    mode,enabled,target,before.bends,after.bends,before.height,after.height,before.lines,after.lines, ...
    before.pinError,after.pinError,numel(ref.v),err,compared);
end

function m = measure(scope,q,s,g,target,side)
names = string(cellfun(@(b) b{1},s.blocks,'UniformOutput',false)); heights = g.positions(:,4)-g.positions(:,2);
ph = get_param([scope '/' char(target)],'PortHandles'); pins = ph.(side); actual = pinY(pins); goals = actual;
for j=1:numel(pins)
    h = get_param(pins(j),'Line');
    if strcmp(side,'Inport'), peer=get_param(h,'SrcPortHandle'); else, peer=get_param(h,'DstPortHandle'); end
    assert(isscalar(peer) && peer>0); goals(j) = pinY(peer);
end
m = struct('blockNames',names,'heights',heights,'height',heights(names==target), ...
    'pinY',actual,'peerY',goals,'pinError',sum(abs(actual-goals)), ...
    'bends',q.numBends,'lines',q.numSignalLines,'connections',nnz(cellfun(@(wire) ~isempty(wire{3}),s.inputs)), ...
    'length',q.totalLineLength,'crossings',q.numCrossings,'throughBlocks',q.numLinesCrossingBlocks, ...
    'overlaps',q.numBlockOverlaps,'nonOrthogonal',q.numNonOrthogonalSegments);
end

function obs = samples(mdl)
r = sim(mdl); raw = r.yout.getElement(1).Values; diag = r.yout.getElement(2).Values;
t = raw.Time; assert(numel(t)==129 && isequal(t,diag.Time));
a = reshape(raw.Data,numel(t),[]); b = reshape(diag.Data,numel(t),[]);
assert(size(a,2)==24 && size(b,2)==4 && all(max(b)-min(b)>0));
for k=1:4
    expected = a(:,6*(k-1)+(1:5))*[1;-1;1;-1;1];
    assert(max(abs(b(:,k)-expected))<=1e-12,'Diagnostic output %d is not the intended ordered bus selection.',k);
end
v = [a b]; probes = {'probe_first','probe_last'};
for k=1:numel(probes)
    p = r.logsout.getElement(probes{k}).Values; assert(isequal(p.Time,t)); v = [v reshape(p.Data,[],1)]; %#ok<AGROW>
end
assert(all(isfinite(v),'all')); obs = struct('t',t,'v',v,'probeNames',{probes});
end

function y = pinY(p)
y = zeros(numel(p),1); for k=1:numel(p), xy=get_param(p(k),'Position'); y(k)=xy(2); end
end

function path = put(scope,type,name,pos,varargin)
path = [scope '/' name]; add_block(['built-in/' type],path,'Position',pos,varargin{:});
end
