function test_comparison_and_labels(fixture)
%TEST_COMPARISON_AND_LABELS R2023b 断言：标签净空诊断与三图只读差分。
% 冻结基线只读复制；候选/参照复用已验收的布局副本。不改任何输入文件。
arguments
    fixture (1,1) string = ""
end
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
here=fileparts(mfilename('fullpath')); addpath(fileparts(here));
if strlength(fixture)==0
    fixture=string(fullfile(here,'..','artifacts','r2023b','tpffb85edd_b61c_4ac3_8b1f_26f90627405c','snj_replay_f90627405c.slx'));
end
[~,tag]=fileparts(tempname); work=fullfile(tempdir,['snj_cmp_' tag]);
[ok,msg,id]=mkdir(work);assert(ok && isempty(id),'%s',msg);
cleanup=onCleanup(@() cleanupAll(work));
if ~isfile(fixture) && nargin==0
    [model,~]=make_complex_fixture(work,24); fixture=string(get_param(model,'FileName'));close_system(model,0);
end
assert(isfile(fixture),'Missing fixture: %s',fixture);
previewAuto=string(fullfile(here,'..','artifacts','layout-pair-r2023b','tp3ce11fd3_2299_443f_9d46_3d9df17ccc2a','snj_preview_da9b78e86867.slx'));
previewRefine=string(fullfile(here,'..','artifacts','layout-pair-r2023b','tpd8fee1d7_f463_4fe9_b7e7_514c8e9f2b09','snj_preview_210e55572c51.slx'));
if ~isfile(previewAuto) || ~isfile(previewRefine)
    [input,files]=diagnosticCopy(fixture,false); %#ok<ASGLU>
    h=load_system(input); owner=onCleanup(@()close_system(h,0));
    sc=[getfullname(h) '/Tracking/ChannelBank'];
    args={'OutputDir',work,'ForceReevaluate',true,'OpenPreview',false};
    % Preserving the old wiring on this scatter increases the crossings.
    % Exercise the routed candidate, with the identical admission gate.
    a=simunanju.previewLayout(sc,args{:},'Mode','auto','Strategies',"channel-routed");
    b=simunanju.previewLayout(sc,args{:},'Mode','refine','Strategies',"refine-routing");
    assert(a.accepted && b.accepted && a.stability.verified && b.stability.verified, ...
        'Expected two verified layouts. Auto: %s. Refine: %s.',a.reason,b.reason);
    previewAuto=a.file;previewRefine=b.file;clear owner files
end
base=['snj_cmp_' tag(end-11:end)];
src=fullfile(work,[base '_src.slx']); cand=fullfile(work,[base '_cand.slx']);
ref=fullfile(work,[base '_ref.slx']); mut=fullfile(work,[base '_mut.slx']);
copyfile(fixture,src); copyfile(previewAuto,cand); copyfile(previewRefine,ref); copyfile(fixture,mut);
srcBytes=readBytes(src); srcHash=Simulink.getFileChecksum(src);
sModel=load_system(src); cModel=load_system(cand); rModel=load_system(ref);
sScope=[get_param(sModel,'Name') '/Tracking/ChannelBank'];
cScope=[get_param(cModel,'Name') '/Tracking/ChannelBank'];
rScope=[get_param(rModel,'Name') '/Tracking/ChannelBank'];

% 标签诊断：合成两块 100 px 水平走廊，长标签必然不足；诊断前后模型不变。
labMdl=matlab.lang.makeValidName(['snj_lab_' tag]);
new_system(labMdl,'Model','ErrorIfShadowed');
closeLab=onCleanup(@() closeIfLoaded(labMdl)); %#ok<NASGU>
add_block('built-in/Gain',[labMdl '/A'],'Position',[40 40 100 80]);
add_block('built-in/Gain',[labMdl '/B'],'Position',[200 40 260 80]);
add_line(labMdl,'A/1','B/1','autorouting','on');
labLines=find_system(labMdl,'SearchDepth',1,'FindAll','on','Type','line');
set_param(labLines,'Name','LONG_SIGNAL_LABEL_FOR_CLEARANCE_TEST_0123456789');
labSem=simunanju.layout.diagramSignature(labMdl); dirty0=get_param(labMdl,'Dirty');
labelReport=simunanju.layout.protectSignalLabels(labMdl);
assert(labelReport.labels==1 && labelReport.possibleShortages==1);
assert(labelReport.rows.horizontalRunSpan>=80 && labelReport.rows.anchorRowSpan==100);
assert(labelReport.rows.shortfall>0 && ~labelReport.measuredRenderedBoxes && ~labelReport.changedModel);
assert(strcmp(get_param(labMdl,'Dirty'),dirty0) && isequaln(labSem,simunanju.layout.diagramSignature(labMdl)));
close_system(labMdl,0);

% 源图只读：诊断前后字节、语义与几何都必须一致。
srcSem=simunanju.layout.diagramSignature(sScope);
[~,srcGeo]=simunanju.layout.diagramSignature(sScope);
before=simunanju.layout.protectSignalLabels(sScope);
assert(strcmp(get_param(sModel,'Dirty'),'off') && isequal(srcBytes,readBytes(src)));
assert(isequaln(before,simunanju.layout.protectSignalLabels(sScope)));
[sNow,gNow]=simunanju.layout.diagramSignature(sScope);
assert(isequaln(srcSem,sNow) && isequaln(srcGeo,gNow));

% 无来源协议：只做描述，不给判定，不给速度倍数。
r0=simunanju.compareLayoutOutputs(sScope,cScope,rScope);
assert(r0.semanticMatch && ~r0.protocolMatched && isempty(r0.speedup));
assert(strcmp(r0.status,'descriptive') && all(strcmp({r0.rows.verdict},'descriptive')));
assert(contains(r0.timingNote,'no speed claim'));

% 协议字段必须完全一致，且指向同一输入校验和。
proto=struct('inputChecksum',srcHash,'scopeSuffix','/Tracking/ChannelBank', ...
    'mode','auto','selection',strings(0,1),'settings',struct('HGap',70,'VGap',40));
r1=simunanju.compareLayoutOutputs(sScope,cScope,rScope,'CandidateProtocol',proto,'ReferenceProtocol',proto);
assert(r1.protocolMatched && strcmp(r1.status,'comparable under supplied matching provenance'));
assert(all(ismember({r1.rows.verdict},{'tie','candidate-lower','reference-lower'})));
assert(isempty(r1.speedup));
bad=proto; bad.settings=struct('HGap',90,'VGap',40);
r2=simunanju.compareLayoutOutputs(sScope,cScope,rScope,'CandidateProtocol',proto,'ReferenceProtocol',bad);
assert(~r2.protocolMatched && isempty(r2.speedup) && strcmp(r2.status,'descriptive'));

% 速度只在同一环境、同一工况、各至少三个正样本时由调用方记录计算。
timing=struct('aSeconds',[1.0 1.1 0.95],'bSeconds',[2.1 1.9 2.0], ...
    'environmentA','R2023b/win32','environmentB','R2023b/win32','regimeA','300-blocks/auto','regimeB','300-blocks/auto');
r3=simunanju.compareLayoutOutputs(sScope,cScope,rScope,'CandidateProtocol',proto,'ReferenceProtocol',proto,'Timing',timing);
assert(abs(r3.speedup-2.0)<1e-12);
timing.environmentB='R2023b/linux';
r4=simunanju.compareLayoutOutputs(sScope,cScope,rScope,'CandidateProtocol',proto,'ReferenceProtocol',proto,'Timing',timing);
assert(isempty(r4.speedup) && contains(r4.timingNote,'no speed claim'));

% 语义一旦不同，任何指标都不再可比。
mroot=load_system(mut); mScope=[get_param(mroot,'Name') '/Tracking/ChannelBank'];
g=find_system(mScope,'SearchDepth',1,'BlockType','Gain');
assert(~isempty(g)); set_param(g{1},'Gain','7.531'); save_system(mroot);
r5=simunanju.compareLayoutOutputs(sScope,cScope,mScope,'CandidateProtocol',proto,'ReferenceProtocol',proto);
assert(~r5.semanticMatch && all(strcmp({r5.rows.verdict},'not-comparable')));
assert(startsWith(r5.status,'not-comparable') && isempty(r5.speedup));
close_system(mroot,0);

% 全过程未改动源文件与已验收副本。
assert(isequal(srcBytes,readBytes(src)) && strcmp(get_param(sModel,'Dirty'),'off'));
assert(strcmp(get_param(cModel,'Dirty'),'off') && strcmp(get_param(rModel,'Dirty'),'off'));
fprintf('test_comparison_and_labels: all assertions passed (%d labels, %d possible shortages)\n', ...
    labelReport.labels,labelReport.possibleShortages);
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end

function bytes=readBytes(file)
f=fopen(file,'rb'); assert(f>=0); c=onCleanup(@() fclose(f)); %#ok<NASGU>
bytes=fread(f,inf,'*uint8');
end

function cleanupAll(work)
names=cellstr(string(find_system('type','block_diagram')));
for k=1:numel(names)
    f=get_param(names{k},'FileName');
    if ~isempty(f) && startsWith(f,[work filesep]), close_system(names{k},0); end
end
rmdir(work,'s');
end
