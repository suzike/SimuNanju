function test_control_graph()
%TEST_CONTROL_GRAPH Control-port graph metadata and folded feedback layout.
[~,token]=fileparts(tempname);
mdl=matlab.lang.makeValidName(['sn_control_' token]);
owned=new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@()close_system(owned,0));
add_block('simulink/Sources/In1',[mdl '/Data'],'Position',[40 100 70 120]);
add_block('simulink/Sources/Constant',[mdl '/Drive'],'Position',[40 160 70 190]);
add_block('simulink/Ports & Subsystems/Enabled Subsystem',[mdl '/Worker'], ...
    'Position',[180 80 280 190]);
phData=get_param([mdl '/Data'],'PortHandles');
phDrive=get_param([mdl '/Drive'],'PortHandles');
phWorker=get_param([mdl '/Worker'],'PortHandles');
add_line(mdl,phData.Outport(1),phWorker.Inport(1),'autorouting','on');
add_line(mdl,phDrive.Outport(1),phWorker.Enable(1),'autorouting','on');

g=simunanju.layout.buildGraph(mdl);
assert(size(g.auxEdges,1)==1);
src=find(strcmp(g.blocks,[mdl '/Drive']),1);
dst=find(strcmp(g.blocks,[mdl '/Worker']),1);
assert(~isempty(src) && ~isempty(dst));
assert(isequal(g.auxEdges(1,1:3),[src dst 1]));
assert(g.auxEdges(1,4)==g.layoutNIn(dst));
assert(g.layoutNIn(dst)==g.nIn(dst)+1);
assert(size(g.layoutEdges,1)==size(g.edges,1)+size(g.auxEdges,1));
gw=simunanju.layout.withPortBlocks(g);
assert(numel(gw.layoutNIn)==numel(gw.blocks));
assert(numel(gw.layoutInOffset)==numel(gw.blocks));
assert(size(gw.layoutEdges,1)==size(gw.edges,1)+size(gw.auxEdges,1));

sz=[90 76;85 76;50 127;35 34];
edges=[1 4 1 1; 1 3 1 1; 2 1 1 1; 2 3 1 2; 4 2 1 1];
[xy,info]=simunanju.layout.layeredLayout(4,sz,edges, ...
    'FoldFeedback',true,'PortRows',true,'NodeGap',5,'HGap',45);
assert(info.foldedFeedbackStates==1);
assert(all(isfinite(xy),'all') && size(xy,1)==4);
for a=1:3
    for b=a+1:4
        ra=[xy(a,:),xy(a,:)+sz(a,:)];
        rb=[xy(b,:),xy(b,:)+sz(b,:)];
        overlap=min(ra(3),rb(3))>max(ra(1),rb(1)) && ...
            min(ra(4),rb(4))>max(ra(2),rb(2));
        assert(~overlap,'Folded feedback layout overlapped nodes %d and %d.',a,b);
    end
end
fprintf('test_control_graph: all assertions passed\n');
end
