function out=test_oriented_layout(frozenFile,outDir)
%TEST_ORIENTED_LAYOUT Real R2023b test: prepend no assumptions about screen axes.
% Each test extends its OWN copy of the 24-channel fixture. The extra chain
% is in the actual observed output path; it also has six monitor branches.
assert(strcmp(version('-release'),'2023b'));
if nargin<2, parent=tempdir; else, parent=outDir; if ~isfolder(parent),mkdir(parent);end,end
folder=tempname(parent); mkdir(folder); if nargin<2,cleanup=onCleanup(@() rmdir(folder,'s'));end
out=struct('folder',folder,'cases',[]); sourceDigest=Simulink.getFileChecksum(frozenFile);
for direction=["left","down","up"]
    data=oneCase(frozenFile,folder,char(direction));
    if isempty(out.cases),out.cases=data;else,out.cases(end+1)=data;end
end
assert(strcmp(sourceDigest,Simulink.getFileChecksum(frozenFile)));
if nargin>=2, f=fopen(fullfile(folder,'observations.json'),'wt','n','UTF-8'); assert(f>=0); c=onCleanup(@() fclose(f)); fprintf(f,'%s\n',jsonencode(out,'PrettyPrint',true));end
end

function data=oneCase(frozenFile,folder,direction)
[~,uid]=fileparts(tempname); mdl=['snj_axis_' direction '_' uid(end-7:end)]; file=fullfile(folder,[mdl '.slx']);
assert(~bdIsLoaded(mdl)&&~isfile(file));[ok,msg]=copyfile(frozenFile,file);assert(ok,'%s',msg);
h=load_system(file); closeSource=onCleanup(@() close_system(h,0)); scope=[mdl '/OrientedOutput'];
add_block('built-in/SubSystem',scope,'Position',[355 218 455 276]);
delete_line(mdl,'Tracking/1','Channels/1');
ports={'Inport','Input';'Outport','Output'};
for j=1:2,add_block(['built-in/' ports{j,1}],[scope '/' ports{j,2}],'Orientation',direction,'Position',[90 75 124 101]+(j-1)*[600 45 600 45]);end
add_line(mdl,'Tracking/1','OrientedOutput/1','autorouting','on');add_line(mdl,'OrientedOutput/1','Channels/1','autorouting','on');
prev='Input/1'; count=48;
for k=1:count
    % Deterministic interleaving across six rows, not the graph's actual ranks.
    xy=[220+mod(11*k,7)*83,110+mod(5*k,9)*57]; tag=sprintf('Stage_%02d',k);
    if mod(k,8)==0, kind='UnitDelay'; args={'SampleTime','0.03125','InitialCondition','0'};
    else,kind='Gain';args={'Gain','0.99'};end
    add_block(['built-in/' kind],[scope '/' tag],'Orientation',direction,'Position',[xy xy+[36 28]],args{:});
    l=add_line(scope,prev,[tag '/1'],'autorouting','on');
    if mod(k,3)==2
        p=double(get_param(l,'Points')); a=p(1,:); b=p(end,:);
        % A genuine legacy detour that crosses several rows; use actual wire tips.
        side=920+mod(k,6)*18; y=720+mod(k,5)*15;
        set_param(l,'Points',[a;side a(2);side y; b(1)-22 y;b(1)-22 b(2);b]);
    end
    prev=[tag '/1'];
    if mod(k,8)==0
        name=[tag '_Tap']; add_block('built-in/Terminator',[scope '/' name],'Orientation',direction,'Position',[xy+[15 15] xy+[45 40]]);
        add_line(scope,prev,[name '/1'],'autorouting','on');
    end
end
add_line(scope,prev,'Output/1','autorouting','on');set_param(mdl,'SimulationCommand','update');save_system(h,file);
[before,g0]=simunanju.layout.diagramSignature(scope); baselineHash=Simulink.getFileChecksum(file);
v0=sim(mdl,'StopTime','4','ReturnWorkspaceOutputs','on');
r=simunanju.previewLayout(scope,'Mode','auto','Strategies',"axis-flow",'OptimizeBlockHeights',false, ...
    'OpenPreview',false,'ForceReevaluate',true,'OutputDir',folder);
why=strjoin({r.trials.reason},'; ');assert(r.accepted && r.stability.verified && isfile(r.file),'%s: %s / %s',direction,r.reason,why);
[unchanged,g1]=simunanju.layout.diagramSignature(scope);assert(isequaln(before,unchanged)&&isequaln(g0,g1)&&strcmp(baselineHash,Simulink.getFileChecksum(file)));
ch=load_system(r.file); closeCopy=onCleanup(@() close_system(ch,0)); after=simunanju.layout.diagramSignature(r.previewScope);
assert(isequaln(before,after),'Orientation or model semantics changed.');
axis=1; sign=1; if ~strcmp(direction,'left'),axis=2;end;if ~strcmp(direction,'down'),sign=-1;end
positions=zeros(1,count);for k=1:count,p=get_param(sprintf('%s/Stage_%02d',r.previewScope,k),'Position');positions(k)=sign*(p(axis)+p(axis+2))/2;end
assert(all(diff(positions)>0),'Stages do not run in the requested direction.');
v1=sim(get_param(ch,'Name'),'StopTime','4','ReturnWorkspaceOutputs','on');
assert(isequal(v0.tout,v1.tout)&&all(isfinite(v0.yout(:)))&&numel(v0.yout)==24*129 && max(v0.yout(:))>min(v0.yout(:)));
err=max(abs(v0.yout(:)-v1.yout(:)));assert(err==0);
data=struct('direction',direction,'scopeBlocks',r.metrics.numBlocks,'modelBlocks',numel(find_system(mdl,'Type','block')), ...
    'crossings',[r.baseline.numCrossings,r.metrics.numCrossings],'bends',[r.baseline.numBends,r.metrics.numBends], ...
    'semanticEqual',true,'sourceUnchanged',true,'maxAbsOutputError',err,'samples',numel(v0.yout),'stable',r.stability.verified,'preview',r.file);
fprintf('PASS %s: %d/%d blocks, crossings %d -> %d, bends %d -> %d, output error %.3g.\n',direction,data.scopeBlocks,data.modelBlocks,data.crossings,data.bends,err);
end
