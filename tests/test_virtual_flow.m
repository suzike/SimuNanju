function test_virtual_flow()
%TEST_VIRTUAL_FLOW No synthetic link may become a line, even when sorting the copy.
folder=tempname; mkdir(folder); clean=onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
[~,tag]=fileparts(folder);
for kind=["tags","bus"]
    mdl=['snj_' char(kind) '_' tag(end-10:end)]; file=fullfile(folder,[mdl '.slx']);
    buildFixture(mdl,file,kind);
    exercise(mdl,file,folder,kind);
end
end

function buildFixture(mdl,file,kind)
h=new_system(mdl,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0)); %#ok<NASGU>
if kind=="bus"
    add_block('built-in/BusCreator',[mdl '/Bus'],'Inputs','3','Position',[270 100 285 280]);
    add_block('built-in/BusSelector',[mdl '/Select'],'OutputSignals','v3,v1,v2','Position',[280 90 295 270]);
    add_line(mdl,'Bus/1','Select/1','autorouting','on');
end
for k=1:3
    id=num2str(k); name=['v' id]; y=50+90*k;
    add_block('built-in/Constant',[mdl '/Drive' id],'Position',[310 y 350 y+30]);
    add_block('built-in/Terminator',[mdl '/Sink' id],'Position',[80 435-y 105 465-y]);
    if kind=="tags"
        add_block('built-in/Goto',[mdl '/Tag' id],'GotoTag',name,'TagVisibility','local','Position',[295 y 340 y+30]);
        add_block('built-in/From',[mdl '/Read' id],'GotoTag',name,'Position',[55 425-y 95 455-y]);
        add_line(mdl,['Drive' id '/1'],['Tag' id '/1'],'autorouting','on');
        add_line(mdl,['Read' id '/1'],['Sink' id '/1'],'autorouting','on');
    else
        set_param(add_line(mdl,['Drive' id '/1'],['Bus/' id],'autorouting','on'),'Name',name);
        add_line(mdl,['Select/' num2str(1+mod(k,3))],['Sink' id '/1'],'autorouting','on');
    end
end
save_system(h,file);
end

function exercise(mdl,file,folder,kind)
h=load_system(file); owner=onCleanup(@()close_system(h,0)); %#ok<NASGU>
[s,g,t]=simunanju.layout.diagramSignature(mdl); hash=Simulink.getFileChecksum(file);
G=simunanju.layout.buildGraph(mdl); v=simunanju.layout.virtualLinks(G);
assert(size(v.tags,1)+size(v.bus,1)==3);
% Deliberately reverse the hint namespace independently of G's block order.
n=numel(G.blocks); names=extractAfter(string(G.blocks(:)),strlength(mdl)+1);
v.tags=n+1-v.tags;
if ~isempty(v.bus), v.bus(:,1:2)=n+1-v.bus(:,1:2); end
[xy,info]=simunanju.layout.placeVirtualFlow(G,v,flipud(names),70,40,8,zeros(0,2),zeros(0,2));
assert(~isfield(info,'routes'),'A synthetic channel escaped the placement solver.');
if kind=="tags"
    assert(all(xy(n+1-v.tags(:,1),1)<xy(n+1-v.tags(:,2),1)),'Tag order was not propagated.');
end
args={'OutputDir',folder,'OpenPreview',false,'ForceReevaluate',true,'Strategies',"virtual-flow"};
partial=simunanju.previewLayout(mdl,args{:},'Selection',"Drive1");
assert(~partial.accepted && isempty(partial.file));
rejected='';
try
    simunanju.previewLayout(mdl,args{:},'Mode',"refine");
catch ME
    rejected=ME.identifier;
end
assert(strcmp(rejected,'simunanju:preview:Mode'));
r=simunanju.previewLayout(mdl,args{:});
assert(r.accepted && r.stability.verified,'%s: %s',kind,strjoin({r.trials.reason},'; '));
ctx=simunanju.Context(mdl); a=simunanju.applyLayoutInPlace(r,ctx);
[s1,g1,t1]=simunanju.layout.diagramSignature(mdl);
assert(a.undo && isequaln(s,s1) && isequal(t,t1) && r.metrics.numBlockOverlaps==0 && ...
    r.metrics.numLinesCrossingBlocks==0 && r.metrics.numNonOrthogonalSegments==0);
assert(r.metrics.numSignalLines==r.baseline.numSignalLines);
if kind=="tags"
    for i=1:3
        send=get_param(sprintf('%s/Tag%d',mdl,i),'Position'); read=get_param(sprintf('%s/Read%d',mdl,i),'Position');
        assert(send(3)<read(1),'A local tag pair was laid out backwards.');
    end
end
st=ctx.undoStack(); st.undo(); [su,gu]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(s,su)&&isequaln(g,gu)); st.redo(); [sr,gr]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(s,sr)&&isequaln(g1,gr)&&strcmp(hash,Simulink.getFileChecksum(file)));
fprintf('PASS virtual %s: %d physical lines, crossing %d -> %d, bends %d -> %d, undo/redo exact.\n', ...
    kind,r.metrics.numSignalLines,r.baseline.numCrossings,r.metrics.numCrossings,r.baseline.numBends,r.metrics.numBends);
end
