function test_layout_style()
%TEST_LAYOUT_STYLE R2023b copy-only styling, complete fanouts and disk readback.
folder = tempname; mkdir(folder); cleanFolder = onCleanup(@() rmdir(folder,'s'));
[source,bank] = make_complex_fixture(folder,24);
src = get_param(source,'Handle'); cleanSource = onCleanup(@() close_system(src,0));
assert(numel(find_system(source,'Type','block')) >= 300);
file = get_param(src,'FileName'); bytes = fileBytes(file);
[sourceSem,sourceGeo] = simunanju.layout.diagramSignature(bank);
sourceStyle = simunanju.layout.styleSnapshot(bank);
st = struct('InportColor',"cyan",'OutportColor','yellow','ShowPropagatedSignals','all');
selected = ["Command","Response","RateLaw_c01_s01","Next_c01_s01"];
[s0,sourceGoal] = simunanju.layout.styleSnapshot(bank,selected,st);
assert(isequaln(s0,sourceStyle) && strcmp(get_param(src,'Dirty'),'off'));

[~,id] = fileparts(folder); model = matlab.lang.makeValidName(['snj_style_' id]);
assert(~bdIsLoaded(model) && isempty(which(model)));
copyFile = fullfile(folder,[model '.slx']); [ok,msg] = copyfile(file,copyFile); assert(ok,'%s',msg);
h = load_system(copyFile); closeCopy = onCleanup(@() close_system(h,0));
scope = [model bank(numel(source)+1:end)];
[before,goal] = simunanju.layout.styleSnapshot(scope,cellstr(selected),st);
assert(isequaln(before,sourceStyle) && isequaln(goal,sourceGoal),'Snapshot retained model-specific identity.');
[sem0,geo0] = simunanju.layout.diagramSignature(scope);
assert(isequaln(sem0,sourceSem) && isequaln(geo0,sourceGeo));

% A supported single-sink source, both port colors, and a protected semantic
% sentinel: the named logged delay also has a real TestPoint on this COPY.
probe = outputPort(scope,'State_c01_s01'); wire = get_param(probe,'Line');
set_param(probe,'TestPoint','on');
assert(strcmp(get_param(wire,'Name'),'delayed_c01_s01') && strcmp(get_param(probe,'DataLogging'),'on') && ...
    strcmp(get_param(probe,'DataLoggingName'),'probe_first'));
[sem0,geo0] = simunanju.layout.diagramSignature(scope);
inner = [scope '/RateLaw_c01_s01']; innerStyle = simunanju.layout.styleSnapshot(inner);
assert(isequaln(before,simunanju.layout.styleSnapshot(scope)));
assert(simunanju.layout.applyLayoutStyle(scope,selected,struct()) == 0);
assert(isequaln(before,simunanju.layout.styleSnapshot(scope)));
assert(simunanju.layout.applyLayoutStyle(scope,selected,st) == 3,'Expected two fills and one propagated display.');
assert(strcmp(get_param([scope '/Command'],'BackgroundColor'),'cyan') && ...
    strcmp(get_param([scope '/Response'],'BackgroundColor'),'yellow') && ...
    strcmp(get_param(outputPort(scope,'RateLaw_c01_s01'),'ShowPropagatedSignals'),'on'));
assert(isequaln(goal,simunanju.layout.styleSnapshot(scope)) && isequaln(innerStyle,simunanju.layout.styleSnapshot(inner)));
assert(strcmp(get_param([scope '/Trim'],'BackgroundColor'),get_param([bank '/Trim'],'BackgroundColor')) && ...
    strcmp(get_param(outputPort(scope,'RateLaw_c02_s01'),'ShowPropagatedSignals'),'off'), ...
    'A direct child outside the selection changed.');
assert(simunanju.layout.applyLayoutStyle(scope,selected,st) == 0,'No-op reported changes.');
assert(get_param(probe,'Line') == wire && strcmp(get_param(probe,'TestPoint'),'on'));
assert(strcmp(get_param([scope '/Command'],'Port'),'1') && strcmp(get_param([scope '/Trim'],'Port'),'2'));

save_system(h,copyFile); clear closeCopy
h = load_system(copyFile); closeCopy = onCleanup(@() close_system(h,0));
assert(isequaln(goal,simunanju.layout.styleSnapshot(scope)) && strcmp(get_param(h,'Dirty'),'off'));
assert(simunanju.layout.applyLayoutStyle(scope,selected,st) == 0 && strcmp(get_param(h,'Dirty'),'off'));
assert(strcmp(get_param(outputPort(scope,'State_c01_s01'),'TestPoint'),'on'));
[~,geo1] = simunanju.layout.diagramSignature(scope); assert(isequaln(geo0,geo1),'Styling moved blocks or rerouted a wire.');
% Compare semantics when the display flag is back at baseline: works whether
% diagramSignature includes that graphical field (old versions) or not.
assert(simunanju.layout.applyLayoutStyle(scope,selected,struct('ShowPropagatedSignals','off')) == 1);
assert(isequaln(simunanju.layout.diagramSignature(scope),sem0),'Behavior, interface, wiring or signal metadata changed.');

% Full-layer [] changes ALL verified subsystem outputs despite Gain, Delay,
% Mux, etc. also advertising the enum. None of those sources may be counted.
[~,fullGoal] = simunanju.layout.styleSnapshot(scope,[],struct('ShowPropagatedSignals','on'));
assert(simunanju.layout.applyLayoutStyle(scope,{},struct('ShowPropagatedSignals','on')) == 24);
assert(isequaln(fullGoal,simunanju.layout.styleSnapshot(scope)));
assert(strcmp(get_param(outputPort(scope,'Drive_c01_s01'),'ShowPropagatedSignals'),'off'));
assert(isequaln(innerStyle,simunanju.layout.styleSnapshot(inner)));
exerciseFanout(scope,h,copyFile);

clear closeCopy
[s1,g1] = simunanju.layout.diagramSignature(bank);
assert(isequaln(sourceSem,s1) && isequaln(sourceGeo,g1) && isequaln(sourceStyle,simunanju.layout.styleSnapshot(bank)));
assert(strcmp(get_param(src,'Dirty'),'off') && isequal(bytes,fileBytes(file)),'Original editor or SLX changed.');
clear cleanSource cleanFolder
fprintf('PASS layout style: source bytes, exact selection, supported propagation, full/mixed fanout and reopened style.\n');
end

function exerciseFanout(scope,h,copyFile)
% Build a genuinely eligible branched network, not a Gain that would ignore
% styling anyway. A slash in a destination name must not select a descendant.
law = 'RateLaw_c02_s01'; next = 'Next_c02_s01'; tap = 'Review//Tap';
add_block('built-in/Terminator',[scope '/' tap],'Position',[750 85 780 105]);
out = outputPort(scope,law); inputs = get_param([scope '/' tap],'PortHandles');
add_line(scope,out,inputs.Inport,'autorouting','on');
set_param(out,'ShowPropagatedSignals','off');
set_param([scope '/Trim'],'BackgroundColor','magenta');
set_param([scope '/Drive_c02_s01'],'ForegroundColor','red'); % exterior sentinel
save_system(h,copyFile);
pre = simunanju.layout.styleSnapshot(scope);
assert(strcmp(get_param(h,'Dirty'),'off'));
[sem,geo] = simunanju.layout.diagramSignature(scope);
parents = get_param(out,'Line'); ends = get_param(parents,'DstPortHandle'); assert(numel(ends) == 2);
on = struct('ShowPropagatedSignals','on'); both = {law,next,tap};
for names = {{law,next},{law,tap},{next,tap}}
    [actual,goal] = simunanju.layout.styleSnapshot(scope,names{1},on);
    assert(isequaln(actual,pre) && isequaln(goal,pre));
    assert(simunanju.layout.applyLayoutStyle(scope,names{1},on) == 0 && strcmp(get_param(h,'Dirty'),'off'));
end
% Validate the ENTIRE request before a legal color accompanying a bad field
% can be written. Do not silently ignore bad names or evaluate text values.
bad = {struct('InportColor','blue','TestPoint','off'), struct('InportColor','blue','DataLogging','off'), ...
    struct('InportColor','blue','Name','renamed'), struct('InportColor','blue','Port','7'), ...
    struct('InportColor','blue','CopyFcn','error(''style:test'',''executed'')'), struct('Gain','2')};
for i = 1:numel(bad)
    mustFail(@() simunanju.layout.applyLayoutStyle(scope,[],bad{i}),'simunanju:style:Field');
end
for value = {[],'red;error(''style:test'')',@sin,[1 0 0],string(missing)}
    mustFail(@() simunanju.layout.applyLayoutStyle(scope,[],struct('InportColor',value{1})),'simunanju:style:Value');
end
mustFail(@() simunanju.layout.applyLayoutStyle(scope,[],struct('ShowPropagatedSignals','auto')),'simunanju:style:Value');
mustFail(@() simunanju.layout.applyLayoutStyle(scope,[],struct('InportColor',{'red','blue'})),'simunanju:style:Schema');
mustFail(@() simunanju.layout.styleSnapshot(scope,[],[]),'simunanju:style:Schema');
mustFail(@() simunanju.layout.applyLayoutStyle(scope,{'Trim',[law '/RateGain']},on),'simunanju:style:Selection');
mustFail(@() simunanju.layout.applyLayoutStyle(scope,{[scope '/Trim']},on),'simunanju:style:Selection');
assert(isequaln(pre,simunanju.layout.styleSnapshot(scope)) && strcmp(get_param(h,'Dirty'),'off'));

[~,goal] = simunanju.layout.styleSnapshot(scope,both,on);
assert(simunanju.layout.applyLayoutStyle(scope,both,on) == 1 && strcmp(get_param(out,'ShowPropagatedSignals'),'on'));
assert(isequaln(simunanju.layout.styleSnapshot(scope),goal) && get_param(out,'Line') == parents && ...
    isequal(sort(get_param(parents,'DstPortHandle')),sort(ends)));
assert(strcmp(get_param([scope '/Trim'],'BackgroundColor'),'magenta') && strcmp(get_param([scope '/Drive_c02_s01'],'ForegroundColor'),'red'));
assert(simunanju.layout.applyLayoutStyle(scope,both,struct('ShowPropagatedSignals','off')) == 1);
[s,g] = simunanju.layout.diagramSignature(scope);
assert(isequaln(s,sem) && isequaln(g,geo) && isequaln(simunanju.layout.styleSnapshot(scope),pre));
end

function p = outputPort(scope,name)
ph = get_param([scope '/' name],'PortHandles'); p = ph.Outport(1);
end

function bytes = fileBytes(file)
f = fopen(file,'rb'); assert(f >= 0); guard = onCleanup(@() fclose(f));
bytes = fread(f,inf,'*uint8');
end

function mustFail(f,id)
try
    f();
catch err
    assert(strcmp(err.identifier,id),'Expected %s; got %s: %s',id,err.identifier,err.message); return
end
error('simunanju:test:ExpectedError','Expected %s.',id);
end
