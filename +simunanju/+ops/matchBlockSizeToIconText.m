function report=matchBlockSizeToIconText(ctx,blocks,opts)
%MATCHBLOCKSIZETOICONTEXT Resize supported blocks so their icon text fits.
% Supported: Constant, Enumerated Constant, Compare To Constant/Zero, Goto,
% From, DataStoreRead/Write/Memory, DataTypeConversion, FromFile/ToFile,
% FromWorkspace/ToWorkspace, GotoTagVisibility and Trigonometry.
% Text extent is estimated from the block's font with java.awt.FontMetrics.
% Blocks keep their centre; connected roots are re-routed best-effort.
% opts.Padding        gap between text and block border (default 6)
% opts.UniformByType  use the largest size per BlockType in the selection
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Padding',6,'UniformByType',true,'Route',true);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('resized',strings(0,1),'skipped',strings(0,1), ...
    'byType',struct(),'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
sys=char(ctx.SystemPath);
handles=resolveBlocks(blocks);
if isempty(handles)
    paths=find_system(sys,'SearchDepth',1,'Type','Block');
    paths=paths(~strcmp(paths,sys));
    handles=zeros(numel(paths),1);
    for k=1:numel(paths), handles(k)=get_param(paths{k},'Handle'); end
end
specs=struct('handle',{},'path',{},'type',{},'text',{},'w',{},'h',{});
for k=1:numel(handles)
    h=handles(k); type=string(get_param(h,'BlockType'));
    text=iconText(h,type);
    if strlength(text)==0
        report.skipped(end+1,1)=string(getfullname(h)); %#ok<AGROW>
        continue
    end
    [w,hgt]=extent(h,text,opts.Padding);
    specs(end+1)=struct('handle',h,'path',string(getfullname(h)), ...
        'type',type,'text',text,'w',w,'h',hgt);
end
if isempty(specs), return; end
if opts.UniformByType
    types=unique([specs.type]);
    for t=types
        idx=find([specs.type]==t);
        uw=max([specs(idx).w]); uh=max([specs(idx).h]);
        for j=idx, specs(j).w=uw; specs(j).h=uh; end
        report.byType.(matlab.lang.makeValidName(char(t)))=[uw uh];
    end
end
% Snapshot all line geometry in this system so undo is exact.
ls=find_system(sys,'SearchDepth',1,'FindAll','on','Type','line'); ls=ls(:);
pts=arrayfun(@(l)get_param(l,'Points'),ls,'UniformOutput',false);
positions=zeros(numel(specs),4); beforePos=zeros(numel(specs),4);
for k=1:numel(specs)
    beforePos(k,:)=get_param(specs(k).handle,'Position');
    p=beforePos(k,:); cx=(p(1)+p(3))/2; cy=(p(2)+p(4))/2;
    positions(k,:)=round([cx-specs(k).w/2 cy-specs(k).h/2 ...
        cx+specs(k).w/2 cy+specs(k).h/2]);
end
try
    for k=1:numel(specs), set_param(specs(k).handle,'Position',positions(k,:)); end
    if opts.Route
        roots=connectedRoots(specs);
        try
            Simulink.BlockDiagram.routeLine(roots);
        catch
        end
    end
catch ME
    for k=1:numel(specs), set_param(specs(k).handle,'Position',beforePos(k,:)); end
    rethrow(ME);
end
afterPos=zeros(numel(specs),4); afterPts=arrayfun(@(l)get_param(l,'Points'),ls,'UniformOutput',false);
for k=1:numel(specs), afterPos(k,:)=get_param(specs(k).handle,'Position'); end
try
    ctx.push("按图标文本匹配块尺寸", ...
        @() applySnap(specs,beforePos,ls,pts), ...
        @() applySnap(specs,afterPos,ls,afterPts));
catch ME
    applySnap(specs,beforePos,ls,pts); rethrow(ME);
end
for k=1:numel(specs)
    if ~isequal(beforePos(k,:),afterPos(k,:))
        report.resized(end+1,1)=specs(k).path; %#ok<AGROW>
    end
end
end

function handles=resolveBlocks(blocks)
handles=zeros(0,1);
if isempty(blocks), return; end
items=blocks;
if ~iscell(items), items=num2cell(items); end
for k=1:numel(items)
    b=items{k};
    if isnumeric(b), h=double(b);
    elseif ischar(b)||isstring(b)
        h=getSimulinkBlockHandle(char(b));
        if h<=0, h=get_param(char(b),'Handle'); end
    else, continue
    end
    if ishandle(h)&&h>0&&strcmp(get_param(h,'Type'),'block')
        handles(end+1,1)=h; %#ok<AGROW>
    end
end
handles=unique(handles,'stable');
end

function text=iconText(h,type)
text="";
try
    switch type
        case 'Constant', text=string(get_param(h,'Value'));
        case 'EnumeratedConstant', text=string(get_param(h,'Value'));
        case 'CompareToConstant', text=string(get_param(h,'Operator'))+" "+string(get_param(h,'Const'));
        case 'CompareToZero', text=string(get_param(h,'Operator'))+" 0";
        case 'Goto', text=string(get_param(h,'GotoTag'));
        case 'From', text=string(get_param(h,'GotoTag'));
        case 'DataStoreRead', text=string(get_param(h,'DataStoreName'));
        case 'DataStoreWrite', text=string(get_param(h,'DataStoreName'));
        case 'DataStoreMemory', text=string(get_param(h,'DataStoreName'));
        case 'DataTypeConversion', text=string(get_param(h,'OutDataTypeStr'));
        case 'FromFile', text=string(get_param(h,'FileName'));
        case 'ToFile', text=string(get_param(h,'FileName'));
        case 'FromWorkspace', text=string(get_param(h,'VariableName'));
        case 'ToWorkspace', text=string(get_param(h,'VariableName'));
        case 'GotoTagVisibility', text=string(get_param(h,'GotoTag'));
        case 'Trigonometry', text=string(get_param(h,'Operator'));
        otherwise, return
    end
catch
    text="";
end
text=replace(text,newline," ");
end

function [w,h]=extent(block,text,padding)
fs=10; fn="Dialog";
try
    fs=get_param(block,'FontSize');
catch
end
try
    fn=string(get_param(block,'FontName'));
catch
end
if ~isnumeric(fs)||~isscalar(fs)||fs<=0, fs=10; end
if strlength(fn)==0||fn=="auto", fn="Dialog"; end
lines=split(string(text),newline);
width=0; lineH=0;
for k=1:numel(lines)
    [tw,th]=measure(char(lines(k)),fn,fs);
    width=max(width,tw); lineH=max(lineH,th);
end
if width<=0, width=numel(char(text))*0.6*fs; end
if lineH<=0, lineH=1.25*fs; end
w=max(20,ceil(width+2*padding));
h=max(20,ceil(lineH*max(1,numel(lines))+2*padding));
end

function [w,h]=measure(text,fontName,fontSize)
w=0; h=0;
try
    if usejava('awt')
        f=java.awt.Font(char(fontName),java.awt.Font.PLAIN,round(fontSize));
        fm=java.awt.Toolkit.getDefaultToolkit().getFontMetrics(f);
        w=double(fm.stringWidth(text));
        h=double(fm.getHeight());
    end
catch
end
if w<=0, w=numel(text)*0.6*fontSize; end
if h<=0, h=1.25*fontSize; end
end

function roots=connectedRoots(specs)
roots=zeros(0,1);
for k=1:numel(specs)
    ph=get_param(specs(k).handle,'PortHandles');
    for p=[ph.Inport(:);ph.Outport(:)].'
        l=get_param(p,'Line');
        if l<=0, continue; end
        r=l; q=get_param(r,'LineParent');
        while q>0, r=q; q=get_param(r,'LineParent'); end
        roots(end+1,1)=r; %#ok<AGROW>
    end
end
roots=unique(roots,'stable');
end

function applySnap(specs,pos,lines,points)
for k=1:numel(specs)
    if ishandle(specs(k).handle)
        set_param(specs(k).handle,'Position',pos(k,:));
    end
end
for k=1:numel(lines)
    if ishandle(lines(k)), set_param(lines(k),'Points',points{k}); end
end
end
