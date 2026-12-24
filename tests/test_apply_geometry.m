function test_apply_geometry()
%TEST_APPLY_GEOMETRY Replay a published layout, not a newly routed equivalent.
% Standalone like the other regressions: addpath(root,tests); test_apply_geometry.
% Only this invocation's uniquely named models and directory are created/closed.
folder = tempname; [ok,msg,id] = mkdir(folder); assert(ok && isempty(id),'%s',msg);
cleanFolder = onCleanup(@() rmdir(folder,'s'));
[~,uid] = fileparts(folder); mdl = ['snj_geom_' uid(end-11:end)];
file = fullfile(folder,[mdl '.slx']); makeSource(mdl,file);
runCase(mdl,file,folder);
fprintf('PASS apply geometry: branched Points, orientation, DryRun, refusal/rollback, borrowed preview, one undo/redo.\n');
end

function runCase(mdl,file,folder)
h = load_system(file); cleanSource = onCleanup(@() closeOwned(h));
ctx = simunanju.Context(mdl); st = ctx.undoStack();
reg = simunanju.undo.ActionStack.registry(); cleanHistory = onCleanup(@() remove(reg,mdl));
source = frame(mdl); disk = bytes(file); ids = lineHandles(mdl);
% Exercise the actual publication contract, but not the changing default portfolio.
r = simunanju.previewLayout(mdl,'OutputDir',folder,'OpenPreview',false, ...
    'Strategies',"port-layers",'OptimizeBlockHeights',false,'ForceReevaluate',true);
assert(r.accepted,'Fixture did not publish an accepted layout: %s',r.reason);
w = load_system(r.file); cleanView = onCleanup(@() closeOwned(w));
viewer = get_param(w,'Object'); goal = frame(r.previewScope); winnerBytes = bytes(r.file);
assert(isequaln(source.semantic,goal.semantic) && strcmp(get_param([mdl '/Mirror'],'Orientation'),'left') && ...
    strcmp(get_param([r.previewScope '/Mirror'],'Orientation'),'right'),'Fixture did not exercise an accepted flip.');
assert(numel(get_param(fanRoot(r.previewScope),'LineChildren'))==3 && ...
    numel(get_param(fanRoot(r.previewScope),'DstPortHandle'))==3,'Need a trunk reporting all three descendant pins.');
assert(~isequal(source.limbs,goal.limbs),'The fixture must change branched Points, not just a block.');

% A redo marker catches a failure that silently commits, clears or forks history.
st.push('redo marker',@() [],@() []); st.undo();
ctx.DryRun = true; dry = simunanju.applyLayoutInPlace(r,ctx); ctx.DryRun = false;
assert(~dry.undo); assertIntact();
rejected = r; rejected.accepted = false;
mustRefuse(@() simunanju.applyLayoutInPlace(rejected,ctx),'simunanju:apply:NotAccepted'); assertIntact();
% Same source port, same three receiving pins (including BOTH inputs of Join),
% identical semantics. Only the partition into existing line segments differs.
bad = incompatibleWinner(folder,r);
mustRefuse(@() simunanju.applyLayoutInPlace(bad,ctx),'simunanju:apply:PreviewChanged'); assertIntact();
% A verified semantic-equivalent tree regrouping is accepted and reversible.
bad.previewChecksum=Simulink.getFileChecksum(bad.file);
bw=load_system(bad.file); cleanBad=onCleanup(@()closeOwned(bw)); %#ok<NASGU>
badFrame=frame(bad.previewScope); clear cleanBad
regroup=simunanju.applyLayoutInPlace(bad,ctx);
assert(regroup.undo && regroup.lineTreeRegrouped && st.depth()==1 && ...
    strcmp(get_param(h,'Dirty'),'on'),'Topology regrouping was not accepted.');
[ms,mg]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(ms,badFrame.semantic) && isequaln(mg,badFrame.geometry) && ...
    isequaln(simunanju.layout.styleSnapshot(mdl),badFrame.style));
st.undo();
restored=frame(mdl);
assert(isequaln(restored.semantic,source.semantic),'Undo changed semantics.');
assert(isequaln(restored.geometry,source.geometry),'Undo changed line geometry.');
assert(isequaln(restored.style,source.style),'Undo changed style.');
assert(isequaln(restored.limbs,source.limbs),'Undo changed the original line-tree partition.');
assert(isequal(restored.quality,source.quality),'Undo changed layout quality counters.');
set_param(h,'Dirty','off');
ids=lineHandles(mdl);
st.clear(); st.push('redo marker',@() [],@() []); st.undo();
assert(~bdIsLoaded(bad.previewScope),'A privately loaded rejected preview leaked.');
% A genuinely different block parameter still has to be refused.
semanticBad=incompatibleWinner(folder,r);
hs=load_system(semanticBad.file); set_param([semanticBad.previewScope '/Mirror'],'Gain','9');
save_system(hs,'SaveDirtyReferencedModels','off'); close_system(hs,0);
semanticBad.previewChecksum=Simulink.getFileChecksum(semanticBad.file);
mustRefuse(@() simunanju.applyLayoutInPlace(semanticBad,ctx),'simunanju:apply:SourceChanged');
assertIntact();
assert(~bdIsLoaded(semanticBad.previewScope),'A privately loaded rejected preview leaked.');

% A real ActionStack refuses push during replay. This exercises compensation
% if registration fails AFTER the live setters/readback, without mocking Simulink.
st.push('registration refusal',@() simunanju.applyLayoutInPlace(r,ctx));
mustRefuse(@() st.undo(),'simunanju:undo:busy');
assert(st.depth()==1 && st.peekUndoName()=="registration refusal" && ~st.canRedo());
assertSourceClean(); st.clear();

ap = simunanju.applyLayoutInPlace(r,ctx);
assert(ap.undo && ap.movedBlocks>0 && ap.copiedNets==numel(get_param(mdl,'Lines')) && ...
    ap.skippedNets==0 && ap.routedFallback==0 && st.depth()==1 && ~st.canRedo(),'%s',ap.reason);
assert(isequaln(frame(mdl),goal),'Actual geometry/metadata or measured metrics differ from the published winner.');
assert(isequal(lineHandles(mdl),ids) && strcmp(get_param(h,'Dirty'),'on') && isequal(bytes(file),disk));
assertBorrowed();
st.undo();
assert(st.depth()==0 && ~st.canUndo() && st.canRedo() && isequaln(frame(mdl),source) && isequal(lineHandles(mdl),ids), ...
    'One undo must restore the original direction and every original trunk/child vertex.');
st.redo();
assert(st.depth()==1 && ~st.canRedo() && isequaln(frame(mdl),goal) && isequal(lineHandles(mdl),ids), ...
    'One redo must replay the accepted frame on the existing tree.');
assert(isequal(bytes(file),disk)); assertBorrowed();

    function assertBorrowed()
        assert(bdIsLoaded(r.previewScope) && ishandle(w) && isequal(viewer,get_param(w,'Object')), ...
            'The caller-owned, already loaded preview was closed or replaced.');
        assert(strcmp(get_param(w,'Dirty'),'off') && isequaln(frame(r.previewScope),goal) && isequal(bytes(r.file),winnerBytes));
    end
    function assertSourceClean()
        assert(isequaln(frame(mdl),source) && isequal(lineHandles(mdl),ids) && ...
            strcmp(get_param(h,'Dirty'),'off') && isequal(bytes(file),disk),'A failed or dry apply changed the source.');
        assertBorrowed();
    end
    function assertIntact()
        assertSourceClean();
        assert(st.depth()==0 && ~st.canUndo() && st.canRedo() && st.peekRedoName()=="redo marker",'History changed.');
    end
end

function makeSource(mdl,file)
h = new_system(mdl,'Model','ErrorIfShadowed'); clean = onCleanup(@() closeOwned(h));
c = add_block('built-in/Constant',[mdl '/Command'],'Position',[40 45 80 75],'Value','17');
g = add_block('built-in/Gain',[mdl '/Mirror'],'Position',[210 70 250 112],'Orientation','left','Gain','3');
m = add_block('built-in/Mux',[mdl '/Join'],'Position',[460 60 468 120],'Inputs','2');
t = add_block('built-in/Terminator',[mdl '/Tap//A'],'Position',[480 200 500 220]);
o = add_block('built-in/Outport',[mdl '/Out'],'Position',[580 83 610 97]);
l = add_line(mdl,'Command/1','Mirror/1','autorouting','on'); set_param(l,'Name','command','Tag','keep');
p = get_param(c,'PortHandles'); set_param(p.Outport,'DataLogging','on','TestPoint','on');
src = get_param(g,'PortHandles'); mux = get_param(m,'PortHandles'); tap = get_param(t,'PortHandles');
for dst = [mux.Inport(:);tap.Inport].', add_line(mdl,src.Outport,dst,'autorouting','on'); end
add_line(mdl,'Join/1','Out/1','autorouting','on');
% Scramble after wiring to retain a shallow three-leaf tree in the source.
set_param(g,'Position',[210 210 250 252]); set_param(t,'Position',[215 220 235 240]);
set_param(m,'Position',[220 205 228 265]); set_param(o,'Position',[215 229 245 243]);
save_system(h,file);
end

function bad = incompatibleWinner(folder,r)
% Create an adversarial *copy*, never edit either the borrowed winner or live model.
[~,uid] = fileparts(tempname); n = ['snj_fork_' uid(end-11:end)]; f = fullfile(folder,[n '.slx']);
assert(~bdIsLoaded(n) && ~isfile(f)); [ok,msg] = copyfile(r.file,f); assert(ok,'%s',msg);
h = load_system(f); clean = onCleanup(@() closeOwned(h));
sp = get_param([n '/Mirror'],'PortHandles'); m = get_param([n '/Join'],'PortHandles'); t = get_param([n '/Tap//A'],'PortHandles');
delete_line(fanRoot(n));
set_param([n '/Mirror'],'Position',[35 60 75 102]); set_param([n '/Join'],'Position',[430 160 438 220]);
set_param([n '/Tap//A'],'Position',[430 360 450 380]);
l = add_line(n,sp.Outport,m.Inport(1),'autorouting','on'); p = double(get_param(l,'Points'));
set_param(l,'Points',[p(1,:);180 p(1,2);180 p(end,2);p(end,:)]);
a = double(get_param(m.Inport(2),'Position')); b = double(get_param(t.Inport,'Position'));
j = round(mean(p([1 end],2))); k = round((j+a(2))/2);
add_line(n,[180 j;300 j;300 a(2);a]); add_line(n,[300 k;350 k;350 b(2);b]);
save_system(h,f);
root = fanRoot(n); assert(numel(get_param(root,'DstPortHandle'))==3 && numel(get_param(root,'LineChildren'))==2);
assert(isequaln(simunanju.layout.diagramSignature(n),simunanju.layout.diagramSignature(r.scope)), ...
    'Negative fixture must differ in branch partition, not semantic endpoints or metadata.');
bad = r; bad.file = f; bad.previewScope = n; bad.metrics = simunanju.metrics.layoutMetrics(n);
end

function f = frame(scope)
[f.semantic,f.geometry] = simunanju.layout.diagramSignature(scope); f.style = simunanju.layout.styleSnapshot(scope);
% Independent oracle: start at each known destination pin and walk UP. Keep
% matrices separate so a displaced junction cannot hide in a joined polyline.
m = get_param([scope '/Join'],'PortHandles'); t = get_param([scope '/Tap//A'],'PortHandles');
pins = [m.Inport(:);t.Inport]; root = fanRoot(scope); f.limbs = cell(size(pins));
for i=1:numel(pins)
    l = get_param(pins(i),'Line'); chain = {};
    while true
        chain{end+1} = get_param(l,'Points'); %#ok<AGROW>
        if l==root, break; end
        l = get_param(l,'LineParent'); assert(isscalar(l) && l>0,'Lost connection to Mirror.');
    end
    f.limbs{i} = chain;
end
q = simunanju.metrics.layoutMetrics(scope);
f.quality = [q.numBlocks q.numSignalLines q.numBranchPoints q.numBlockOverlaps ...
    q.numLinesCrossingBlocks q.numNonOrthogonalSegments q.numCrossings q.numBends q.totalLineLength];
end

function l = fanRoot(scope)
p = get_param([scope '/Mirror'],'PortHandles'); l = get_param(p.Outport,'Line');
end

function ids = lineHandles(scope)
ids = sort(find_system(scope,'SearchDepth',1,'FindAll','on','Type','line'));
end

function b = bytes(file)
f = fopen(file,'rb'); assert(f>=0); clean = onCleanup(@() fclose(f));
b = fread(f,Inf,'*uint8');
end

function mustRefuse(f,prefix)
try
    f();
catch err
    assert(startsWith(err.identifier,prefix),'Expected %s; got %s: %s',prefix,err.identifier,err.message); return
end
error('simunanju:test:UnexpectedApply','An incompatible transaction was accepted.');
end

function closeOwned(h)
if ishandle(h), close_system(h,0); end
end
