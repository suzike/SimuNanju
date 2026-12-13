function evidence = test_complex_ports(fixtureFile)
% Exercise the port arrangement transaction on an actual multi-channel fixture,
% not a disconnected set of port blocks. Only the unique local copy is edited.
folder=tempname; mkdir(folder); [~,u]=fileparts(folder); name=['snj_ports_' u(max(1,end-9):end)];
file=fullfile(folder,[name '.slx']); [ok,msg]=copyfile(fixtureFile,file); assert(ok,'%s',msg);
h=load_system(file); close=onCleanup(@() tidy(h,folder)); %#ok<NASGU>
sub=find_system(name,'LookUnderMasks','none','FollowLinks','off','BlockType','SubSystem');
systems=[{name};sub(:)]; best=0; mostBlocks=0; scope='';
for i=1:numel(systems)
    b=find_system(systems{i},'SearchDepth',1,'LookUnderMasks','none','FollowLinks','off','Type','block');
    b=b(~strcmp(b,systems{i}));
    ports=b(cellfun(@(p) ismember(get_param(p,'BlockType'),{'Inport','Outport'}),b));
    if numel(ports)>best || (numel(ports)==best && numel(b)>mostBlocks)
        best=numel(ports); mostBlocks=numel(b); scope=systems{i}; chosen=ports;
    end
end
assert(best>=3 && ~isempty(scope),'Fixture has no meaningful multiport scope.');
% Shuffle each side deliberately; keep model semantics and all connections.
for side={'Inport','Outport'}
    ports=chosen(strcmp(cellfun(@(p) get_param(p,'BlockType'),chosen,'UniformOutput',false),side{1}));
    if isempty(ports), continue; end
    numbers=cellfun(@(p) str2double(get_param(p,'Port')),ports); [~,ord]=sort(numbers); ports=ports(ord);
    for j=1:numel(ports)
        p=get_param(ports{j},'Position'); wh=p(3:4)-p(1:2);
        xy=[p(1)+15*mod(j,3),100+45*(numel(ports)-j)]; set_param(ports{j},'Position',[xy xy+wh]);
    end
end
[sem0,g0]=simunanju.layout.diagramSignature(scope); q0=simunanju.metrics.layoutMetrics(scope);
ctx=simunanju.Context(scope,{}); st=ctx.undoStack(); d=st.depth();
simunanju.actions.ArrangePortBlocks().run(ctx);
[sem1,g1]=simunanju.layout.diagramSignature(scope); q1=simunanju.metrics.layoutMetrics(scope);
assert(isequaln(sem0,sem1) && st.depth()==d+1 && ~isequal(g0.positions,g1.positions));
assert(q0.portBlockChecks.numIncorrectYOrder>0 && q1.portBlockChecks.numIncorrectYOrder==0);
st.undo(); [sem2,g2]=simunanju.layout.diagramSignature(scope);
assert(isequaln(sem2,sem0)&&isequal(g2.positions,g0.positions)&&st.depth()==d,'Undo failed to restore block positions or port connections.');
st.redo(); [sem3,g3]=simunanju.layout.diagramSignature(scope);
assert(isequaln(sem3,sem1)&&isequal(g3.positions,g1.positions),'Redo differs from applied positions/connections.');
evidence=struct('fixture',fixtureFile,'relativeScope',scope(numel(name)+1:end),'ports',best,'scopeBlockCount',mostBlocks, ...
    'beforeOrderErrors',q0.portBlockChecks.numIncorrectYOrder,'afterOrderErrors',q1.portBlockChecks.numIncorrectYOrder, ...
    'semanticsRoundTrip',true,'blockPositionsRoundTrip',true,'exactUndoWireGeometry',isequaln(g0.segments,g2.segments), ...
    'exactRedoWireGeometry',isequaln(g1.segments,g3.segments));
assert(evidence.exactUndoWireGeometry && evidence.exactRedoWireGeometry, ...
    'simunanju:test:WireReplay','Branched port arrangement lost original or applied vertices.');
st.clear();
fprintf('PASS port order %d -> %d (%d ports); one-step position/semantics undo and redo; exact wire geometry undo=%d redo=%d\n', ...
    evidence.beforeOrderErrors,evidence.afterOrderErrors,best,evidence.exactUndoWireGeometry,evidence.exactRedoWireGeometry);
end
function tidy(h,folder)
if ishandle(h), close_system(h,0); end
if isfolder(folder), rmdir(folder,'s'); end
end
