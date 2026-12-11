function test_dirty_diagram_preview()
% Exercise real dirty-root publication, including reloading both review files.
folder = tempname; mkdir(folder); cleanFiles = onCleanup(@() rmdir(folder,'s'));
% A preloaded library belongs to the caller; never use a namesake library.
factory = fullfile(matlabroot,'toolbox','simulink','blocks','library','slpidlib.slx');
if ~bdIsLoaded('slpidlib')
    lib = load_system(factory); cleanLibrary = onCleanup(@() close_system(lib,0));
end
assert(strcmp(get_param('slpidlib','FileName'),factory) && strcmp(get_param('slpidlib','Dirty'),'off'));
[~,id] = fileparts(folder); mdl = matlab.lang.makeValidName(['snj_dirty_' id]);
h = new_system(mdl,'Model','ErrorIfShadowed');
try
    runCases(folder,mdl,h);
catch err
    close_system(h,0); rethrow(err);
end
close_system(h,0); clear cleanFiles
fprintf('PASS dirty diagram preview: live graph, review pair, source history/selection, cancellation and ownership.\n');
end

function runCases(folder,mdl,h)
out = fullfile(folder,'results'); mkdir(out);
marker = fullfile(out,'keep.txt'); f = fopen(marker,'wt'); assert(f>=0); fprintf(f,'keep'); fclose(f);
file = fullfile(folder,[mdl '.slx']);
% The disk model has only two *separated* constants. The rest is never saved.
a = add_block('built-in/Constant',[mdl '/A'],'Position',[420 280 460 304],'Value','1');
b = add_block('built-in/Constant',[mdl '/B'],'Position',[600 280 640 304],'Value','2');
set_param(mdl,'StopTime','17.25'); save_system(h,file); bytes = readBytes(file);
% Mixed odd/even centers exercise the one-pixel grid rounding of diagram copies.
set_param(b,'Position',[431 285 470 308]); set_param(a,'Value','23');
ws = get_param(h,'ModelWorkspace'); assignin(ws,'liveOnly',23);
% Positions from an R2023b canvas: copying rounded Gain/PID x by -1,
% but Sum/Inport x by 0. Exact rounding can depend on the overall bounds.
add_block('built-in/Gain',[mdl '/fb'],'Position',[296 -105 326 -75]);
add_block('built-in/Sum',[mdl '/sum_err'],'Position',[215 -175 245 -135],'Inputs','+-');
add_block('built-in/Inport',[mdl '/u_ref'],'Position',[135 -240 175 -220],'Port','1');
ref = 'slpidlib/PID Controller';
pid = add_block(ref,[mdl '/PID'],'Position',[521 -235 581 -175],'P','2.75');
pidValues = get_param(pid,'MaskValues');
add_block('built-in/Inport',[mdl '/Command'],'Position',[60 67 90 81],'Port','2','OutDataTypeStr','single');
z = add_block('built-in/Outport',[mdl '/Z'],'Position',[260 67 290 81],'Port','1');
y = add_block('built-in/Outport',[mdl '/Y'],'Position',[260 127 290 141],'Port','2');
add_line(mdl,'Command/1','Z/1','autorouting','on'); add_line(mdl,'Command/1','Y/1','autorouting','on');
p = get_param([mdl '/Command'],'PortHandles'); wire = get_param(p.Outport,'Line');
set_param(wire,'Name','command','Tag','review_net','Description','branched command');
set_param(p.Outport,'DataLogging','on','DataLoggingNameMode','Custom','DataLoggingName','cmd_trace','TestPoint','on');
set_param(b,'Selected','on'); % preview the layer, not just the selected (unwired) block
[s0,g0] = simunanju.layout.diagramSignature(mdl); q0 = simunanju.metrics.layoutMetrics(mdl);
models0 = loadedModels(); cwd = pwd;
selected0 = selection(mdl); assert(ismember(b,selected0) && strcmp(get_param(h,'Dirty'),'on'));
stack = simunanju.undo.ActionStack.of(mdl); reg = simunanju.undo.ActionStack.registry();
cleanStack = onCleanup(@() remove(reg,mdl));
stack.push('redo marker',@() [],@() []); stack.undo();
reports = 0;
args = {'OpenPreview',false,'Strategies',"separate-y",'HGap',91,'VGap',37,'PortMargin',78,'OrderIterations',2};
r = simunanju.previewCurrentDiagram(h,'OutputDir',out,'OnProgress',@progress,args{:});
assert(r.accepted && ~r.cancelled && reports>0 && strcmp(r.kind,'diagram-only') && strcmp(r.strategy,'separate-y'));
assert(r.baseline.numBlockOverlaps==1 && r.metrics.numBlockOverlaps==0);
assert(isequaln(q0,r.liveBaseline) && simunanju.metrics.qualityGate(q0,r.metrics) && ~isempty(r.liveGateReason));
assert(isscalar(r.linkedPID) && strcmp(r.linkedPID.Path,'PID') && isequal(r.linkedPID.MaskValues,pidValues));
assert(strcmp(r.sourceScope,mdl) && isequal(r.sourceFile,get_param(h,'FileName')) && strcmp(r.sourceDirty,'on'));
assert(strcmp(r.source,r.baselineFile) && strcmp(r.scope,r.baselineScope) && isfile(r.source) && isfile(r.file));
assert(isequal(models0,loadedModels()) && strcmp(cwd,pwd));
assert(isequal(readBytes(file),bytes) && isequal(selection(mdl),selected0) && strcmp(get_param(h,'Dirty'),'on'));
[s1,g1] = simunanju.layout.diagramSignature(mdl);
assert(isequaln(s0,s1) && isequaln(g0,g1) && get_param(p.Outport,'Line')==wire && strcmp(get_param(a,'Value'),'23'));
assert(strcmp(get_param(z,'Port'),'1') && strcmp(get_param(y,'Port'),'2') && stack.depth()==0 && stack.peekRedoName()=="redo marker");
assert(strcmp(fileread(marker),'keep') && isequal(entries(folder),sort({[mdl '.slx'],'results'})));
published = dir(fullfile(out,'**','*.slx')); assert(numel(published)==2);

for pair = { {r.source,r.scope}, {r.file,r.previewScope} }
    paths = pair{1}; ph = load_system(paths{1}); closeCopy = onCleanup(@() close_system(ph,0));
    sc = paths{2}; [s,g] = simunanju.layout.diagramSignature(sc);
    assert(isequaln(s,s0),'Canonical endpoints/metadata differ.');
    if strcmp(sc,r.scope)
        d = double(g.positions)-double(g0.positions);
        assert(isequal(d(:,1:2),d(:,3:4)),'Clone resized a block.');
        measured = max(abs(d(:,1:2)-r.cloneBlockOffset),[],'all');
        assert(measured==r.cloneMaxResidual && measured<=1,'Unexpected clone rounding.');
    end
    assert(strcmp(get_param([sc '/Z'],'Port'),'1') && strcmp(get_param([sc '/Y'],'Port'),'2'));
    assert(strcmp(get_param([sc '/Command'],'OutDataTypeStr'),'single') && strcmp(get_param([sc '/A'],'Value'),'23'));
    leaf = [sc '/PID']; assert(strcmp(get_param(leaf,'StaticLinkStatus'),'resolved') && strcmp(get_param(leaf,'ReferenceBlock'),ref));
    assert(strcmp(get_param(leaf,'Mask'),'on') && isequal(get_param(leaf,'MaskValues'),pidValues));
    assert(~hasVariable(get_param(ph,'ModelWorkspace'),'liveOnly') && ~strcmp(get_param(ph,'StopTime'),'17.25'));
    clear closeCopy
end

% Cancellation, unwritable destinations (without changing OS ACLs), and
% unsupported scopes must not leave files/models behind or consume redo.
rejectDir = fullfile(folder,'unpublished');
c = simunanju.previewCurrentDiagram(h,'OutputDir',rejectDir,'IsCancelled',@() true,args{:});
assert(c.cancelled && ~c.accepted && isempty(c.file) && isempty(c.source) && ~isfolder(rejectDir));
mustFail(@() simunanju.previewCurrentDiagram(h,'OutputDir',marker,args{:}),'simunanju:preview:Output');
sub = add_block('built-in/SubSystem',[mdl '/Nested']);
child = add_block('built-in/Constant',[mdl '/Nested/Const']);
c = simunanju.previewCurrentDiagram(sub,'OutputDir',rejectDir,'OpenPreview',false,'Strategies',"route-only");
assert(~c.accepted && ~c.cancelled && numel(c.trials)==1 && ~isfolder(rejectDir));
set_param(child,'CopyFcn','error(''test:CopyRan'',''Preview ran a block callback.'')');
mustFail(@() simunanju.previewCurrentDiagram(sub,'OutputDir',rejectDir,args{:}),'simunanju:preview:ExternalContext');
% A mask or a library link is no longer a refusal (the instance is an ordinary
% block in this layer; layout only writes its Position). tests/test_linked_block_layout.m
% covers that policy end to end.
set_param(sub,'Permissions','NoReadOrWrite');
mustFail(@() simunanju.previewCurrentDiagram(sub,'OutputDir',rejectDir,args{:}),'simunanju:preview:ProtectedScope');
assert(strcmp(get_param(sub,'Permissions'),'NoReadOrWrite') && ~isfolder(rejectDir));
assert(isequal(models0,loadedModels()) && strcmp(cwd,pwd) && isequal(readBytes(file),bytes));
assert(isequal(selection(mdl),selected0) && strcmp(fileread(marker),'keep') && stack.peekRedoName()=="redo marker");
clear cleanStack

    function progress(step,total,label)
        assert(step>=0 && step<=total && ~isempty(label)); reports = reports+1;
    end
end

function mustFail(f,id)
try
    f();
catch err
    assert(strcmp(err.identifier,id),'Expected %s, got %s: %s',id,err.identifier,err.message); return
end
error('simunanju:test:ExpectedError','Expected %s.',id);
end

function h = selection(scope)
h = sort(find_system(scope,'SearchDepth',1,'FindAll','on','Selected','on'));
end

function names = loadedModels()
names = sort(find_system('SearchDepth',0,'Type','block_diagram','BlockDiagramType','model'));
end

function names = entries(folder)
f = dir(folder); names = sort(setdiff({f.name},{'.','..'}));
end

function bytes = readBytes(file)
f = fopen(file,'rb'); assert(f>=0); c = onCleanup(@() fclose(f));
bytes = fread(f,inf,'*uint8');
end
