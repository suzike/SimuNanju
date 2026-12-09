function r=protectSignalLabels(scope,selection)
%PROTECTSIGNALABELS Read-only horizontal label-clearance diagnostic.
% Reports an estimate, NOT the bounding box or position of a rendered label.
% One row per (driver port, nonempty stored label). Two horizontal estimates:
%   horizontalRunSpan - longest unobstructed horizontal wire segment, and
%   anchorRowSpan     - unobstructed horizontal corridor at the root segment's
%                       midpoint row (covers vertical and diagonal routing).
% clearSpan is their maximum; a label fits only if estimatedWidth <= clearSpan.
% Only wholly selected nets participate in an explicit selection. Never moves
% a label or block, edits a line, compiles a model or resolves an expression.
if nargin<2,selection=[];end
scope=getfullname(get_param(scope,'Handle'));
sel=simunanju.layout.resolveLayoutTargets(scope,selection,true);
paths=cellstr(string(scope)+"/"+sel.all); boxes=zeros(numel(paths),4);
for k=1:numel(paths),boxes(k,:)=get_param(paths{k},'Position');end
rows=struct('driver',{},'port',{},'label',{},'sinks',{},'horizontalRunSpan',{}, ...
    'anchorRowSpan',{},'clearSpan',{},'estimatedWidth',{},'shortfall',{});
roots=get_param(scope,'Lines'); named=0;
for k=1:numel(roots)
    h=roots(k).Handle; src=get_param(h,'SrcPortHandle'); dst=get_param(h,'DstPortHandle');
    if ~isscalar(src)||src<=0||isempty(dst)||any(dst<=0),continue;end
    driver=get_param(src,'Parent'); driver=string(driver(numel(scope)+2:end));
    if sel.explicit
        owners=arrayfun(@(p)string(get_param(p,'Parent')),dst(:));
        if ~ismember(driver,sel.names)||~all(ismember(extractAfter(owners,strlength(scope)+1),sel.names)),continue;end
    end
    % The stored name lives on the root segment; children report it too, so
    % keep the widest horizontal run over the tree but anchor the corridor at
    % the root midpoint, which is where Simulink places the label.
    anchorSpan=freeIntervalAtRow(midpoint(get_param(h,'Points')),boxes);
    todo=h; tags=strings(0,1); spans=zeros(0,1); sizes=zeros(0,1);
    while ~isempty(todo)
        handle=todo(end); todo(end)=[]; kids=get_param(handle,'LineChildren'); todo=[todo(:);kids(kids>0)];
        tag=string(get_param(handle,'Name')); if strlength(tag)==0,continue;end
        tags(end+1,1)=tag; pts=get_param(handle,'Points'); spans(end+1,1)=freeSpan(pts,boxes); %#ok<AGROW>
        fs=get_param(handle,'FontSize'); if ~isnumeric(fs),fs=str2double(fs);end
        if ~isscalar(fs)||~isfinite(fs)||fs<=0,fs=10;end
        sizes(end+1,1)=fs; %#ok<AGROW>
    end
    if isempty(tags),continue;end
    named=named+1; port=get_param(src,'PortNumber');
    for tag=unique(tags).'
        idx=tags==tag; runSpan=max(spans(idx)); fs=max(sizes(idx)); available=max(runSpan,anchorSpan);
        % Explicit typography proxy: 0.6 em for narrow characters, 1.0 em for
        % others, nominal 96 dpi; no claim about zoom, glyph shaping or placement.
        words=splitlines(tag); longest=0;
        for t=1:numel(words)
            ch=double(char(words(t))); units=sum(0.6*(ch<256)+(ch>=256)); longest=max(longest,units);
        end
        required=ceil(longest*fs*96/72)+6;
        rows(end+1)=struct('driver',char(driver),'port',port,'label',char(tag),'sinks',numel(unique(dst)), ...
            'horizontalRunSpan',runSpan,'anchorRowSpan',anchorSpan,'clearSpan',available, ...
            'estimatedWidth',required,'shortfall',max(0,required-available));
    end
end
if ~isempty(rows)
    [~,ord]=sortrows([string({rows.driver}).',string([rows.port]).',string({rows.label}).']);rows=rows(ord);
end
r=struct('scope',scope,'kind','read-only-horizontal-clearance-proxy','namedTrees',named, ...
    'labels',numel(rows),'possibleShortages',nnz([rows.shortfall]>0),'rows',rows, ...
    'measuredRenderedBoxes',false,'changedModel',false);
end

function m=midpoint(p)
if isempty(p), m=[0 0]; return; end
m=[(p(1,1)+p(end,1))/2,(p(1,2)+p(end,2))/2];
end

function available=freeSpan(p,boxes)
available=0;
for i=1:size(p,1)-1
    a=p(i,:);b=p(i+1,:);if a(2)~=b(2)||a(1)==b(1),continue;end
    x=sort([a(1),b(1)]); y=a(2);
    hit=boxes(boxes(:,2)-2<y & boxes(:,4)+2>y & boxes(:,1)<x(2) & boxes(:,3)>x(1),[1 3]);
    hit=sortrows(hit,1); cursor=x(1);
    for j=1:size(hit,1)
        available=max(available,min(hit(j,1)-2,x(2))-cursor);cursor=max(cursor,hit(j,2)+2);
    end
    available=max(available,x(2)-cursor);
end
end

function available=freeIntervalAtRow(m,boxes)
% Largest block-free horizontal interval on the anchor row that contains the
% anchor. An anchor on a block edge is allowed; strictly inside a block is not.
available=0; x0=m(1); y0=m(2);
row=boxes(boxes(:,2)-2<y0 & boxes(:,4)+2>y0,:);
if any(row(:,1)<x0 & row(:,3)>x0), return; end
left=max([0;row(row(:,3)<=x0,3)]);
right=min([1e6;row(row(:,1)>=x0,1)]);
available=max(0,right-left);
end
