function [changed,note] = tidyTerminals(scope)
%TIDYTERMINALS Try two local reductions on a disposable whole-layer trial.
% Move an otherwise free source onto its sole sink's row; shorten a shallow
% fan that goes beyond ALL endpoints only to double back. Never touch a pin,
% rebuild a tree, or change a destination. previewPass compares with the best
% preceding candidate and discards this separate trial on any regression.
scope=getfullname(get_param(scope,'Handle'));
query={'SearchDepth',1,'FindAll','on','FollowLinks','off','LookUnderMasks','all', ...
    'IncludeCommented','on','Parent',scope};
b=find_system(scope,query{:},'Type','block'); b=b(:); moved=0; fans=0;
if isempty(b), changed=false; note='无块'; return; end
rect=reshape(cell2mat(vals(b,'Position')),[],4); types=vals(b,'BlockType');
% These are leaf producers. Do not move an interface anchor or a subsystem
% with unconnected inputs merely because it happens to have only one wire.
for i=reshape(find(ismember(types,{'Constant','Ground','From'})),1,[])
    h=b(i); ph=get_param(h,'PortHandles');
    if numel(ph.Outport)~=1 || ~strcmp(get_param(h,'Orientation'),'right') || ...
            ~isempty(get_param(h,'MoveFcn')) || ~strcmp(get_param(h,'Commented'),'off'), continue; end
    l=get_param(ph.Outport,'Line'); if ~isscalar(l)||l<=0 || any(get_param(l,'LineChildren')>0), continue; end
    q=double(get_param(l,'Points')); dp=get_param(l,'DstPortHandle');
    if size(q,1)<2 || ~isscalar(dp) || dp<=0 || q(1,1)>=q(end,1) || ...
            ~strcmp(get_param(dp,'PortType'),'inport') || ~strcmp(get_param(get_param(dp,'Parent'),'Orientation'),'right'), continue; end
    dy=q(end,2)-q(1,2); p=rect(i,:)+[0 dy 0 dy];
    if dy==0 || p(2)<0 || p(4)>32760, continue; end
    other=rect; other(i,:)=[];
    if any(all(p(1:2)<other(:,3:4)+6 & other(:,1:2)<p(3:4)+6,2)), continue; end
    line=[q(1,1) q(end,2); q(end,:)];
    if ~clearPath(line,other), continue; end
    old=q; set_param(h,'Position',p); q=double(get_param(l,'Points'));
    if ~isequal(double(get_param(h,'Position')),p) || q(1,2)~=q(end,2)
        set_param(h,'Position',rect(i,:)); set_param(l,'Points',old); continue
    end
    set_param(l,'Points',q([1 end],:)); rect(i,:)=p; moved=moved+1;
end
list=get_param(scope,'Lines');
for l=reshape([list.Handle],1,[])
    ch=get_param(l,'LineChildren'); ch=ch(ch>0); k=numel(ch);
    if k<2 || any(cellfun(@(v)any(v>0),vals(ch,'LineChildren'))), continue; end
    p=double(get_param(l,'Points')); tips=vals(ch,'Points');
    if size(p,1)<2 || any(cellfun(@(v) size(v,1)<2, tips)),continue;end
    s=p(1,:); dest=zeros(k,2); junction=p(end,:);
    for i=1:k, dest(i,:)=tips{i}(end,:); end
    if ~all(cellfun(@(q)isequal(q(1,:),junction),tips)), continue; end
    lo=min([s(2);dest(:,2)]); hi=max([s(2);dest(:,2)]);
    if junction(2)>=lo && junction(2)<=hi, continue; end
    if all(dest(:,2)>=s(2)), row=min(dest(:,2));
    elseif all(dest(:,2)<=s(2)), row=max(dest(:,2)); else, continue; end
    width=min(dest(:,1))-s(1); if width<20,continue;end
    oldLen=lengthOf(p)+sum(cellfun(@lengthOf,tips));
    % Put the branch just before the nearest destination column. That is the
    % reference invariant (split within 80 px of the adjacent target port) and it
    % shortens the trunk. Mid-span positions remain as fallbacks so a blocked
    % channel does not lose the candidate entirely.
    near=min(dest(:,1))-12;
    x=unique(round([near s(1)+0.6*width s(1)+0.35*width]/5)*5,'stable');
    for trunkX=unique(x,'stable')
        B=[trunkX row]; proposal=cell(k,1); trunk=simplify([s;trunkX s(2);B]);
        for i=1:k, proposal{i}=simplify([B;trunkX dest(i,2);dest(i,:)]); end
        if ~clearPath(trunk,rect) || ~all(cellfun(@(q)clearPath(q,rect),proposal)) || ...
                lengthOf(trunk)+sum(cellfun(@lengthOf,proposal))>=oldLen,continue;end
        set_param(l,'Points',trunk);
        for i=1:k, set_param(ch(i),'Points',proposal{i}); end
        fans=fans+1; break
    end
end
changed=moved+fans>0; note=sprintf('对齐 %d 个单线源；缩短 %d 个回折分叉',moved,fans);
end

function v=vals(h,key)
v=get_param(h(:),key); if ~iscell(v), v={v}; end; v=v(:);
end
function l=lengthOf(p)
l=sum(sum(abs(diff(double(p),1,1))));
end
function p=simplify(p)
p=p([true;any(diff(p,1,1)~=0,2)],:);
end
function ok=clearPath(q,r)
ok=true;
for k=1:size(q,1)-1
    lo=min(q(k:k+1,:),[],1); hi=max(q(k:k+1,:),[],1);
    if any(all(hi>r(:,1:2)+0.5 & lo<r(:,3:4)-0.5,2)),ok=false;return;end
end
end
