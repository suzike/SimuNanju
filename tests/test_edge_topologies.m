function test_edge_topologies()
%TEST_EDGE_TOPOLOGIES North/South pins and a self loop must not corrupt a layout.
% Two topologies from the reference's expanded corpus that our benchmarks do not
% contain. The contract here is safety first: either the pass publishes a layout
% with no hard defect, or it refuses and leaves the diagram byte-identical. A
% crash, a partial write or a semantic change is a failure either way.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
work=tempname; [ok,msg,id]=mkdir(work); assert(ok&&isempty(id),'%s',msg);
cleanWork=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
[~,uid]=fileparts(tempname); tag=uid(end-11:end);
runCase(work,'ns',   matlab.lang.makeValidName(['snj_ns_' tag]),   @buildNorthSouth);
runCase(work,'loop', matlab.lang.makeValidName(['snj_sl_' tag]),   @buildSelfLoop);
end

function runCase(work,tag,mdl,builder)
f=fullfile(work,[mdl '.slx']); builder(mdl,f);
h=load_system(f); clean=onCleanup(@() closeOwned(h)); %#ok<NASGU>
s=[mdl '/L'];
[sem0,~]=simunanju.layout.diagramSignature(s); disk=bytes(f);
before=simunanju.metrics.layoutMetrics(s);
r=simunanju.previewLayout(s,'OutputDir',work,'OpenPreview',false,'Mode','auto','ForceReevaluate',true);
if r.accepted
    pv=load_system(r.file); owned=onCleanup(@()closeOwned(pv)); %#ok<NASGU>
    m=simunanju.metrics.layoutMetrics(r.previewScope);
    assert(isequaln(sem0,simunanju.layout.diagramSignature(r.previewScope)), ...
        '%s: the reloaded preview changed the wiring.',tag);
    assert(m.numBlockOverlaps==0&&m.numLinesCrossingBlocks==0&&m.numNonOrthogonalSegments==0, ...
        '%s: published layout has a hard defect ov%d th%d diag%d.',tag, ...
        m.numBlockOverlaps,m.numLinesCrossingBlocks,m.numNonOrthogonalSegments);
    assert(isequaln(sem0,simunanju.layout.diagramSignature(s)),'%s: semantics changed.',tag);
    assert(isequal(bytes(f),disk),'%s: the source file was written.',tag);
    fprintf('  %-5s accepted via %s: cross %d->%d, bend %d->%d\n',tag,r.strategy, ...
        before.numCrossings,m.numCrossings,before.numBends,m.numBends);
else
    assert(isequaln(sem0,simunanju.layout.diagramSignature(s)),'%s: a refused pass changed semantics.',tag);
    assert(isequal(bytes(f),disk),'%s: a refused pass wrote the file.',tag);
    fprintf('  %-5s refused: %s\n',tag,r.reason);
end
end

function buildNorthSouth(mdl,file)
h=new_system(mdl,'Model','ErrorIfShadowed'); clean=onCleanup(@() closeOwned(h)); %#ok<NASGU>
s=[mdl '/L']; add_block('built-in/SubSystem',s);
add_block('built-in/Inport',[s '/in'],'Position',[120 40 134 70],'Orientation','down');
g=add_block('built-in/Gain',[s '/g'],'Position',[200 120 240 160]);
add_block('built-in/Outport',[s '/out'],'Position',[400 140 430 154]);
add_line(s,'in/1','g/1','autorouting','on');
add_line(s,'g/1','out/1','autorouting','on');
save_system(h,file);
end

function buildSelfLoop(mdl,file)
h=new_system(mdl,'Model','ErrorIfShadowed'); clean=onCleanup(@() closeOwned(h)); %#ok<NASGU>
s=[mdl '/L']; add_block('built-in/SubSystem',s);
add_block('built-in/Inport',[s '/in'],'Position',[20 100 50 114]);
add_block('built-in/Sum',[s '/sum'],'Inputs','++','Position',[120 95 150 125]);
add_block('built-in/Outport',[s '/out'],'Position',[320 100 350 114]);
add_line(s,'in/1','sum/1','autorouting','on');
add_line(s,'sum/1','out/1','autorouting','on');
add_line(s,'sum/1','sum/2','autorouting','on');   % the block feeds itself
save_system(h,file);
end

function b=bytes(f)
h=fopen(f,'rb'); assert(h>=0); c=onCleanup(@() fclose(h)); %#ok<NASGU>
b=fread(h,Inf,'*uint8');
end

function closeOwned(h)
try
    close_system(get_param(h,'Name'),0);
catch
end
end
