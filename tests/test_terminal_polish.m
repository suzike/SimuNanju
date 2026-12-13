function test_terminal_polish()
% A real, freshly scattered diagram with one avoidable source jog and a
% branched Command net. Judge the LIVE post-apply lines, not the preview J.
source=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos','slrgex_stt_boiler.slx');
assert(isfile(source),'Missing boiler demo'); folder=tempname; mkdir(folder);
cleanup=onCleanup(@()rmdir(folder,'s')); %#ok<NASGU>
[~,id]=fileparts(folder); mdl=['snj_boil_' id(end-11:end)]; f=fullfile(folder,[mdl '.slx']);
assert(~bdIsLoaded(mdl)); copyfile(source,f); fileattrib(f,'+w');
rstate=rng; restore=onCleanup(@()rng(rstate)); %#ok<NASGU>
h=load_system(f); owner=onCleanup(@()close_system(h,0)); b=find_system(mdl,'SearchDepth',1,'Type','block','Parent',mdl);
rng(7,'twister'); for k=1:numel(b), p=get_param(b{k},'Position'); xy=[20+round(rand*900) 20+round(rand*700)]; set_param(b{k},'Position',[xy xy+p(3:4)-p(1:2)]); end
assert(strcmpi(get_param(h,'FileName'),f)); save_system(h,f,'SaveDirtyReferencedModels','off'); clear owner
h=load_system(f); owner=onCleanup(@()close_system(h,0)); %#ok<NASGU>
[sig,g0]=simunanju.layout.diagramSignature(mdl);
bytes=Simulink.getFileChecksum(f); ctx=simunanju.Context(mdl);
r=simunanju.previewLayout(mdl,'OutputDir',folder,'OpenPreview',false,'ForceReevaluate',true);
assert(r.accepted,'No accepted layout on the scrambled demo.'); a=simunanju.applyLayoutInPlace(r,ctx);
m=simunanju.metrics.layoutMetrics(mdl);
assert(a.undo && all([m.numBlockOverlaps m.numLinesCrossingBlocks m.numNonOrthogonalSegments m.numCrossings]==0) && m.numBends<=5, ...
    '%s: crossings %d, bends %d, through %d. %s',r.strategy,m.numCrossings,m.numBends,m.numLinesCrossingBlocks, ...
    strjoin(arrayfun(@(t)[t.strategy ': ' t.reason],r.trials,'UniformOutput',false),'; '));
p=get_param([mdl '/HIGH'],'PortHandles'); pts=get_param(get_param(p.Outport,'Line'),'Points');
assert(all(pts(:,2)==pts(1,2)) && all(diff(pts(:,1))>=0),'The HIGH wire must actually be horizontal.');
p=get_param([mdl '/State Transition Table'],'PortHandles'); l=get_param(p.Outport,'Line'); trunk=get_param(l,'Points');
ch=get_param(l,'LineChildren'); ch=ch(ch>0); assert(numel(ch)==2); y=trunk(1,2);
for k=1:numel(ch), pts=get_param(ch(k),'Points'); assert(isequal(trunk(end,:),pts(1,:))); y(end+1)=pts(end,2); end %#ok<AGROW>
assert(all(trunk(:,2)>=min(y)&trunk(:,2)<=max(y)),'The trunk still doubles back outside the actual endpoint rows.');
assert(isequaln(sig,simunanju.layout.diagramSignature(mdl))); ctx.undoStack().undo();
assert(m.numFarSplitPoints==0,'The Command split is still far from the ports it feeds.');
[su,gu]=simunanju.layout.diagramSignature(mdl); assert(isequaln(su,sig)&&isequaln(gu,g0)&&strcmp(bytes,Simulink.getFileChecksum(f)));
fprintf('PASS boiler live: HIGH horizontal; both Command limbs meet a bounded junction; %d bends, length %.0f, one exact undo.\n',m.numBends,m.totalLineLength);
end
