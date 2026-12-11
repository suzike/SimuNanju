function result = test_incremental_refine()
%TEST_INCREMENTAL_REFINE R2023b saved-copy regression, independent of public dispatch.
%   Assertions: dirty edits (including a new signal and manual bends) survive
%   cloning; only the intended block moves; all other Points and semantics
%   survive save/reload; pin error AND a gated metric improve; replay is a
%   true no-write no-op; a second fresh copy produces the identical geometry.
folder = tempname; [ok,msg] = mkdir(folder); assert(ok,'%s',msg);
files = onCleanup(@() rmdir(folder,'s'));result = exerciseBank(folder);
checkFullLayer(folder);
fprintf(['PASS incremental refine: %d channels, %d blocks in layer; %d moved (%g px). ' ...
    'Pin error %g -> %g px; bends %d -> %d; nonorthogonal segments %d -> %d; ' ...
    'length %.1f -> %.1f. Replay 0 moves; independent rerun identical.\n'], ...
    result.channels,result.blocks,result.moved,result.maxShift,result.gapBefore,result.gapAfter, ...
    result.bends,result.nonOrthogonal,result.length);
end

function r = exerciseBank(folder)
channels = 24; [mdl,scope] = make_complex_fixture(folder,channels);
source = get_param(mdl,'Handle'); closeSource = onCleanup(@() close_system(source,0));file = get_param(mdl,'FileName'); wired = 'Error_c01_s01';
% Extend the real 24-channel vector path by adding zero, in clear space to
% the right of the bank. Sum input #1 is NOT at the center of the block.
pack = [scope '/Pack']; output = [scope '/Response']; sumPath = [scope '/ReadSum'];
p = pin(pack,'Outport',1); y = p(2);
delete_line(scope,'Pack/1','Response/1');
add_block('built-in/Sum',sumPath,'Position',[1340 y-20 1380 y+40],'Inputs','++','IconShape','rectangular');
p = pin(sumPath,'Inport',1); dy = y-p(2); set_param(sumPath,'Position',get_param(sumPath,'Position')+[0 dy 0 dy]);
add_block('built-in/Constant',[scope '/Zero'],'Value','0','Position',[1190 y+90 1230 y+120]);
p = pin(sumPath,'Outport',1); set_param(output,'Position',[1510 p(2)-7 1540 p(2)+7]);
add_line(scope,'Pack/1','ReadSum/1','autorouting','on'); add_line(scope,'Zero/1','ReadSum/2','autorouting','on');
add_line(scope,'ReadSum/1','Response/1','autorouting','on');
assert(pinGap(pack,sumPath)==0,'Failed to establish the clean readout row.');
save_system(source,file,'SaveDirtyReferencedModels','off'); checksum = Simulink.getFileChecksum(file);
oldSum = get_param(sumPath,'Position'); oldRoute = wirePoints(scope,wired);
assert(getSimulinkBlockHandle([scope '/LocalGain'])==-1 && strcmp(get_param(source,'Dirty'),'off'));

% User edits only in memory. The old saved file has neither this block nor
% this intentional detour. The 10-pixel nudge is measured at the real pins.
set_param(sumPath,'Position',oldSum+[20 0 20 0]);
newPath = [scope '/LocalGain']; g = add_block('built-in/Gain',newPath,'Gain','1', ...
    'Position',[1120 y-15 1170 y+15]);
delete_line(scope,'Pack/1','ReadSum/1');
add_line(scope,'Pack/1','LocalGain/1','autorouting','on');
add_line(scope,'LocalGain/1','ReadSum/1','autorouting','on');
set_param(g,'Position',get_param(g,'Position')+[0 10 0 10]);
% Explicit, shortest one-jog routes model the small kinks left by a nudge.
% An independent wire below has actual authored bends that must NOT be erased.
setJog(pack,newPath); setJog(newPath,sumPath);
set_param(outputLine(newPath),'Name','local_readout','Tag','dirty_edit');
p = wirePoints(scope,wired); a = p(1,:); b = p(end,:); lane = max(a(2),b(2))+85;
hand = [a;a(1)+20 a(2);a(1)+20 lane;b(1)-15 lane;b(1)-15 b(2);b];
set_param(outputLine([scope '/' wired]),'Points',hand);
liveRoute = wirePoints(scope,wired);
assert(~isequal(oldRoute,liveRoute) && any(liveRoute(:,2)==lane),'Manual lane not present.');
set_param(g,'Selected','on'); selected = sort(find_system(scope,'SearchDepth',1,'FindAll','on','Selected','on'));
assert(ismember(g,selected) && strcmp(get_param(source,'Dirty'),'on'));
[live,liveGeo] = simunanju.layout.diagramSignature(scope);
liveGap = abs(pinGap(newPath,sumPath)); metrics = simunanju.metrics.layoutMetrics(scope);
assert(liveGap>0 && liveGap<=12 && metrics.numBlocks>=24*6 && metrics.numBranchPoints>0);

% Snapshot the CURRENT subsystem, not copyfile(sourceFile,...). Reopen a
% pristine saved baseline before every trial, just as the preview engine does.
name = freshName('baseline'); baselineFile = fullfile(folder,[name '.slx']);
h = new_system(name,'Model','ErrorIfShadowed'); closeBaseline = onCleanup(@() close_system(h,0));
Simulink.SubSystem.copyContentsToBlockDiagram(scope,h);
save_system(h,baselineFile,'SaveDirtyReferencedModels','off'); clear closeBaseline
h = load_system(baselineFile); closeBaseline = onCleanup(@() close_system(h,0));
[base,bg] = simunanju.layout.diagramSignature(name); bm = simunanju.metrics.layoutMetrics(name);
assert(isequaln(base,live),'Baseline came from stale topology or lost signal attributes.');
labels = cellfun(@(v) v{1},base.blocks,'UniformOutput',false);
newRow = find(strcmp(labels,'LocalGain')); assert(isscalar(newRow));
delta = double(bg.positions)-double(liveGeo.positions); lo = min(delta(:,1:2),[],1); hi = max(delta(:,1:2),[],1);
assert(isequal(delta(:,1:2),delta(:,3:4)) && all(hi-lo<=2),'Clone changed coarse placement or block size.');
% Subsystem copies may translate the diagram and round positions by one px.
% Confirm the hand-set lane stayed at its relative height, not just that it exists.
copyRoute = wirePoints(name,wired); assert(abs((max(copyRoute(:,2))-copyRoute(1,2)) - ...
    (lane-liveRoute(1,2)))<=2,'The copy did not read the latest manual route.');
copyGain = [name '/LocalGain']; copySum = [name '/ReadSum'];
assert(abs(pinGap(copyGain,copySum)-pinGap(newPath,sumPath))<=2,'Lost dirty pin offset.');
startGaps = abs([pinGap([name '/Pack'],copyGain),pinGap(copyGain,copySum)]);
assert(all(startGaps>0 & startGaps<=12),'Fresh copy must contain correctable pin offsets.');
expectedGap = sum(startGaps);
clear closeBaseline
names = ["Pack","LocalGain","ReadSum","Error_c01_s01","RateLaw_c01_s01","State_c01_s01"];
for trial = 1:2
    copy = freshName('trial'); dest = fullfile(folder,[copy '.slx']);
    [ok,msg] = copyfile(baselineFile,dest); assert(ok,'%s',msg);
    h = load_system(dest); closeCopy = onCleanup(@() close_system(h,0));
    [s0,g0] = simunanju.layout.diagramSignature(copy); assert(isequaln(s0,base) && isequaln(g0,bg));
    if trial==1
        assert(simunanju.layout.refineAlignment(copy,names,struct('RefineMaxShift',0))==0);
        assert(simunanju.layout.refineAlignment(copy,["LocalGain","Zero"],struct())==0, ...
            'Disconnected selected blocks must not use unselected neighbours as alignment targets.');
        assert(strcmp(get_param(h,'Dirty'),'off'),'No-op dirtied a fresh copy.');
        [s,g0check] = simunanju.layout.diagramSignature(copy); assert(isequaln(s,s0) && isequaln(g0check,g0));
    end
    changed = simunanju.layout.refineAlignment(copy,names,struct());
    assert(changed==1,'Expected exactly the new gain to move, got %g.',changed);
    q = simunanju.metrics.layoutMetrics(copy); [ok,why] = simunanju.metrics.qualityGate(bm,q);
    assert(ok,'In-memory trial failed the unmodified gate: %s',why);
    save_system(h,dest,'SaveDirtyReferencedModels','off'); clear closeCopy
    h = load_system(dest); closeCopy = onCleanup(@() close_system(h,0));
    [s1,g1] = simunanju.layout.diagramSignature(copy); measured = simunanju.metrics.layoutMetrics(copy);
    assert(isequaln(s1,base),'Port order, connectivity, block parameters or signal metadata changed.');
    d = double(g1.positions)-double(bg.positions); rows = find(any(d~=0,2));
    assert(isequal(rows,newRow) && all(d(:,[1 3])==0,'all') && isequal(d(:,2),d(:,4)) && ...
        abs(d(newRow,2))<=12,'Changed another row, column, size or the coarse placement.');
    endGaps = abs([pinGap([copy '/Pack'],[copy '/LocalGain']),pinGap([copy '/LocalGain'],[copy '/ReadSum'])]);
    gap = sum(endGaps);
    % Copy rounding can put the two anchors one pixel apart. Snap exactly to
    % a physical pin, improve the total, and do not worsen the other edge.
    assert(any(endGaps==0) && all(endGaps<=startGaps) && gap<expectedGap, ...
        'No measurable improvement at the real Mux output / Sum input #1.');
    fixed = @(segs) segs(~contains(segs,'LocalGain')); % unique block name, absent in other net keys
    assert(isequal(fixed(bg.segments),fixed(g1.segments)) && isequal(copyRoute,wirePoints(copy,wired)), ...
        'A non-incident net, shared branch, feedback or hand-authored route changed.');
    [ok,why] = simunanju.metrics.qualityGate(bm,measured); assert(ok,'Reopened gate: %s',why);
    assert(measured.numBends<bm.numBends || measured.numNonOrthogonalSegments<bm.numNonOrthogonalSegments || ...
        measured.totalLineLength<bm.totalLineLength,'No independently measured routing improvement.');
    assert(simunanju.layout.refineAlignment(copy,flip(names),struct())==0 && strcmp(get_param(h,'Dirty'),'off'), ...
        'Second pass is not an actual no-write fixed point.');
    [s2,g2] = simunanju.layout.diagramSignature(copy); assert(isequaln(s1,s2) && isequaln(g1,g2));
    if trial==1, replay = g1; else, assert(isequaln(replay,g1),'Fresh trial was not reproducible.'); end
    clear closeCopy
end
[sem,geo] = simunanju.layout.diagramSignature(scope);
assert(isequaln(live,sem) && isequaln(liveGeo,geo) && strcmp(get_param(source,'Dirty'),'on') && ...
    isequal(selected,sort(find_system(scope,'SearchDepth',1,'FindAll','on','Selected','on'))) && ...
    strcmp(get_param(source,'FileName'),file) && strcmp(Simulink.getFileChecksum(file),checksum), ...
    'Changed the dirty source, its selection, or the original saved file.');
r = struct('channels',channels,'blocks',bm.numBlocks,'moved',changed,'maxShift',abs(d(newRow,2)), ...
    'gapBefore',expectedGap,'gapAfter',gap,'bends',[bm.numBends measured.numBends], ...
    'nonOrthogonal',[bm.numNonOrthogonalSegments measured.numNonOrthogonalSegments], ...
    'length',[bm.totalLineLength measured.totalLineLength]);
end

function checkFullLayer(folder)
% Empty selection, default vs opt-in budget, no creeping, colliding proposal,
% a masked peer (ordinary block: its Position may change), backward wire, and a
% hand detour BETWEEN selected ordinary blocks.
name = freshName('limits'); h = new_system(name,'Model','ErrorIfShadowed'); cl = onCleanup(@() close_system(h,0));
file = fullfile(folder,[name '.slx']);
for item = {'Near',100,10; 'Far',200,15; 'Blocked',300,10; 'Masked',400,10; 'Hand',500,10}.'
    t = item{1}; y = item{2}; off = item{3};
    a = [name '/' t 'A']; b = [name '/' t 'B'];
    add_block('built-in/Constant',a,'Position',[100 y 135 y+30]);
    add_block('built-in/Gain',b,'Position',[300 y+off 345 y+30+off]);
    add_line(name,[t 'A/1'],[t 'B/1']);
    if strcmp(t,'Masked'), Simulink.Mask.create(a); end
    if strcmp(t,'Hand')
        p = wirePoints(name,[t 'A']); s = p(1,:); d = p(end,:);
        set_param(outputLine(a),'Points',[s;180 s(2);180 y+70;250 y+70;250 d(2);d]);
    end
end
% Whichever endpoint one tries to snap, its swept rectangle hits a no-port block.
add_block('built-in/SubSystem',[name '/ObstacleB'],'Position',[295 288 350 305]);
add_block('built-in/SubSystem',[name '/ObstacleA'],'Position',[95 335 140 355]);
add_block('built-in/Constant',[name '/BackwardA'],'Position',[300 635 340 665]);
add_block('built-in/Gain',[name '/BackwardB'],'Position',[100 645 135 675]);
add_line(name,'BackwardA/1','BackwardB/1','autorouting','on');
% A pinned external port, if mistakenly counted as an ordinary peer, would
% otherwise yield another attractive 10-pixel snap.
add_block('built-in/Inport',[name '/Boundary'],'Position',[100 708 130 722]);
add_block('built-in/Gain',[name '/BoundaryGain'],'Position',[300 710 345 740]);
add_line(name,'Boundary/1','BoundaryGain/1');
save_system(h,file,'SaveDirtyReferencedModels','off'); clear cl
h = load_system(file); cl = onCleanup(@() close_system(h,0));[base,g0] = simunanju.layout.diagramSignature(name); before = wirePoints(name,'HandA');
assert(simunanju.layout.refineAlignment(name,[],struct())==2, ...
    'Default full-layer pass should fix Near and the masked pair.');
assert(pinGap([name '/NearA'],[name '/NearB'])==0 && abs(pinGap([name '/FarA'],[name '/FarB']))==15 && ...
    pinGap([name '/MaskedA'],[name '/MaskedB'])==0,'Only the near and masked pairs are in budget.');
assert(simunanju.layout.refineAlignment(name,[],struct())==0,'No incremental march toward far rows.');
assert(simunanju.layout.refineAlignment(name,[],struct('RefineMaxShift',20))==1 && ...
    pinGap([name '/FarA'],[name '/FarB'])==0,'Explicit 20-pixel budget should also reach Far.');
[s1,g1] = simunanju.layout.diagramSignature(name); paths = cellfun(@(b) b{1},base.blocks,'UniformOutput',false);
moved = sort(paths(any(g0.positions~=g1.positions,2)));
assert(isequaln(base,s1) && isequal(moved,{'FarB';'MaskedB';'NearB'}), ...
    'Unexpected moved set: %s',strjoin(moved,', '));
untouched = @(segs) segs(~contains(segs,["NearA","FarA","MaskedA"]));
assert(isequal(before,wirePoints(name,'HandA')) && isequal(untouched(g0.segments),untouched(g1.segments)), ...
    'A protected route changed during full-layer refinement.');
end

function n = freshName(role)
[~,tag] = fileparts(tempname); n = matlab.lang.makeValidName(['snj_inc_' role '_' tag]);
assert(~bdIsLoaded(n) && isempty(which(n)),'Scratch model name collision.');
end

function p = pin(b,kind,index)
ph = get_param(b,'PortHandles'); pins = ph.(kind); p = double(get_param(pins(index),'Position'));
end

function gap = pinGap(source,dest)
a = pin(source,'Outport',1); b = pin(dest,'Inport',1); gap = b(2)-a(2);
end

function line = outputLine(b)
ph = get_param(b,'PortHandles'); line = get_param(ph.Outport(1),'Line');
end

function p = wirePoints(scope,driver)
p = double(get_param(outputLine([scope '/' driver]),'Points'));
end

function setJog(source,dest)
% Preserve the connected line's actual tips, not the approach-point X values.
ph = get_param(dest,'PortHandles'); l = get_param(ph.Inport(1),'Line'); p = double(get_param(l,'Points'));
s = p(1,:); d = p(end,:); x = round((s(1)+d(1))/2);
if s(1)<x && x<d(1) && s(2)~=d(2), set_param(l,'Points',[s;x s(2);x d(2);d]); end
assert(pinGap(source,dest)~=0,'Fixture lost the hand-made pin offset.');
end
