function evidence=test_wide_interface(fixtureFile)
%TEST_WIDE_INTERFACE Arrange 48 connected ports in a multi-channel feedback model.
% Only the disposable copy is instrumented. Preserve the original vector and
% compare a second, nontrivial vector produced through every port being moved.
folder=tempname; mkdir(folder); [~,uid]=fileparts(folder); mdl=['snj_io_' uid(end-8:end)];
file=fullfile(folder,[mdl '.slx']); [ok,msg]=copyfile(fixtureFile,file); assert(ok,'%s',msg);
h=load_system(file); cleanup=onCleanup(@() tidy(h,folder));
sourceChecksum=Simulink.getFileChecksum(fixtureFile);
ph=get_param([mdl '/Tracking/ChannelBank/Pack'],'PortHandles'); n=numel(ph.Inport); assert(n>=24);
scope=[mdl '/TelemetryInterface'];
add_block('built-in/Demux',[mdl '/InstrumentInput'],'Outputs',num2str(n),'Position',[450 280 460 280+14*n]);
add_block('built-in/SubSystem',scope,'Position',[580 280 695 280+14*n]);
add_block('built-in/Mux',[mdl '/InstrumentOutput'],'Inputs',num2str(n),'Position',[785 280 795 280+14*n]);
add_block('built-in/Outport',[mdl '/Diagnostics'],'Port','2','Position',[895 320 930 340]);
add_line(mdl,'Tracking/1','InstrumentInput/1','autorouting','on');
for k=1:n
    in=sprintf('measure_%02d',k); out=sprintf('monitor_%02d',k); gain=sprintf('scale_%02d',k); z=sprintf('hold_%02d',k);
    y=60+50*k; rev=60+50*(n-k+1); x1=45+10*mod(k,3); x2=455+15*mod(k,4);
    add_block('built-in/Inport',[scope '/' in],'Port',num2str(k),'Position',[x1 rev x1+30 rev+16]);
    add_block('built-in/Outport',[scope '/' out],'Port',num2str(k),'Position',[x2 rev x2+30 rev+16]);
    add_block('built-in/Gain',[scope '/' gain],'Gain',num2str(1+k/100,17),'Position',[160 y 210 y+28]);
    add_block('built-in/UnitDelay',[scope '/' z],'SampleTime','0.03125','InitialCondition',num2str(k/128,17), ...
        'Position',[287 y 327 y+28]);
    add_line(scope,[in '/1'],[gain '/1'],'autorouting','on');
    add_line(scope,[gain '/1'],[z '/1'],'autorouting','on');
    line=add_line(scope,[z '/1'],[out '/1'],'autorouting','on'); set_param(line,'Name',out);
    add_line(mdl,sprintf('InstrumentInput/%d',k),sprintf('TelemetryInterface/%d',k),'autorouting','on');
    add_line(mdl,sprintf('TelemetryInterface/%d',k),sprintf('InstrumentOutput/%d',k),'autorouting','on');
end
add_line(mdl,'InstrumentOutput/1','Diagnostics/1','autorouting','on'); set_param(mdl,'SimulationCommand','update');
[values0,t0]=runOutputs(mdl); [s0,g0]=simunanju.layout.diagramSignature(scope); root0=simunanju.layout.diagramSignature(mdl);
a=simunanju.metrics.layoutMetrics(scope); ctx=simunanju.Context(scope,{}); st=ctx.undoStack(); depth=st.depth();
simunanju.dispatch('arrangePortBlocks',scope);
b=simunanju.metrics.layoutMetrics(scope); [s1,g1]=simunanju.layout.diagramSignature(scope);
assert(a.portBlockChecks.numIncorrectYOrder==n*(n-1) && b.portBlockChecks.numIncorrectYOrder==0 && b.portBlockChecks.numIncorrectX==0);
assert(st.depth()==depth+1 && isequaln(s0,s1) && isequaln(root0,simunanju.layout.diagramSignature(mdl)));
[values1,t1]=runOutputs(mdl); assert(isequal(t0,t1) && isequal(size(values0),size(values1)) && all(isfinite(values1(:))));
err=max(abs(values1(:)-values0(:))); assert(err<=1e-12 && max(values0(:))>min(values0(:)));
simunanju.dispatch('undoLastEdit',scope); [su,gu]=simunanju.layout.diagramSignature(scope); assert(isequaln(su,s0)&&isequal(gu.positions,g0.positions));
simunanju.dispatch('redoLastEdit',scope); [sr,gr]=simunanju.layout.diagramSignature(scope); assert(isequaln(sr,s1)&&isequal(gr.positions,g1.positions));
assert(strcmp(sourceChecksum,Simulink.getFileChecksum(fixtureFile)));
evidence=struct('ports',2*n,'scopeBlocks',a.numBlocks,'totalBlocks',numel(find_system(mdl,'LookUnderMasks','none','FollowLinks','off','Type','block')), ...
    'orderErrorsBefore',a.portBlockChecks.numIncorrectYOrder,'orderErrorsAfter',b.portBlockChecks.numIncorrectYOrder, ...
    'samples',numel(values1),'maxAbsError',err,'undoPointsExact',isequaln(gu.segments,g0.segments), ...
    'redoPointsExact',isequaln(gr.segments,g1.segments),'positionsAndEndpointsRoundTrip',true);
assert(evidence.undoPointsExact && evidence.redoPointsExact,'simunanju:test:WireReplay','Actual signal polyline vertices were not restored: undo=%d, redo=%d',evidence.undoPointsExact,evidence.redoPointsExact);
% Undo must not overwrite a subsequent manual edit of an affected wire, even
% when the ports still have exactly the positions recorded by the command.
p=get_param([scope '/measure_01'],'PortHandles'); wire=get_param(p.Outport(1),'Line');
points=get_param(wire,'Points'); a0=points(1,:); a1=points(end,:); detour=min(points(:,2))-35;
mid=[a0(1)+10,a0(2);a0(1)+10,detour;a1(1)-12,detour;a1(1)-12,a1(2)];
set_param(wire,'Points',[a0;mid;a1]);
[sEdited,gEdited]=simunanju.layout.diagramSignature(scope); assert(~isequaln(gEdited.segments,gr.segments));
rejected=false; errorId='';
try, st.undo(); catch err0, rejected=true; errorId=err0.identifier; end
[sGuard,gGuard]=simunanju.layout.diagramSignature(scope);
assert(rejected && st.depth()==depth+1 && isequaln(sEdited,sGuard) && isequaln(gEdited,gGuard), ...
    'simunanju:test:ExternalWireEdit','A manual wire edit was not preserved by the history guard.');
evidence.externalWireEditPreserved=true; evidence.guardErrorId=errorId;
fprintf('PASS wide interface: %d connected ports, %d scope blocks, order errors %d -> %d. %d scalar samples incl. diagnostic outputs; max delta %.3g. Undo/redo exact wire points: %d/%d.\n', ...
    evidence.ports,a.numBlocks,evidence.orderErrorsBefore,evidence.orderErrorsAfter,evidence.samples,err,evidence.undoPointsExact,evidence.redoPointsExact);
st.clear();
end
function [v,t]=runOutputs(mdl)
out=sim(mdl,'StopTime','4','ReturnWorkspaceOutputs','on','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
assert(out.yout.numElements==2); a=out.yout.getElement(1).Values;b=out.yout.getElement(2).Values;
t=a.Time; assert(isequal(t,b.Time)); v=[reshape(a.Data,numel(t),[]) reshape(b.Data,numel(t),[])];
end
function tidy(h,folder)
if ishandle(h),close_system(h,0);end
if isfolder(folder),rmdir(folder,'s');end
end
