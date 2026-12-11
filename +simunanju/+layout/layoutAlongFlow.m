function [changed,detail]=layoutAlongFlow(scope,names,opt)
%LAYOUTALONGFLOW Lay out a uniformly flipped/vertical data-flow graph in a copy.
% Work in coordinates (u = forward, v = across); write only Position, never
% Orientation. Mixed directions, callbacks and layouts colliding with fixed
% blocks are not guessed. External endpoints never supply alignment targets.
scope=getfullname(get_param(scope,'Handle')); changed=false; detail='not applicable';
if nargin<2,names=[];end
if nargin<3,opt=struct();end
targets=simunanju.layout.resolveLayoutTargets(scope,names,true);
bs=cellstr(string(scope)+"/"+targets.names); if numel(bs)<3,return;end
pos=cell2mat(cellfun(@(b)get_param(b,'Position'),bs,'UniformOutput',false));
ph=cellfun(@(b)get_param(b,'PortHandles'),bs,'UniformOutput',false);
active=~cellfun(@(p)isempty(p.Inport)&&isempty(p.Outport),ph);
if nnz(active)<3,return;end
blocks=bs(active);rect=pos(active,:);ph=ph(active);n=numel(blocks);
ori=cellfun(@(b)get_param(b,'Orientation'),blocks,'UniformOutput',false);
if ~all(strcmp(ori,ori{1})) || ~ismember(ori{1},{'left','up','down'}),return;end
orient=ori{1}; detail=orient;
for i=1:n
    % Library-linked and masked blocks are ordinary nodes: this pass only
    % writes Position, and neither the library nor the block's contents are
    % touched. Non-data pins and MoveFcn are still refused.
    if any(~structfun(@isempty,rmfield(ph{i},{'Inport','Outport'}))) || ~isempty(get_param(blocks{i},'MoveFcn'))
        detail='unsupported block or pin';return
    end
end
wh=rect(:,3:4)-rect(:,1:2);
switch orient
    case 'left', old=[-rect(:,3),rect(:,2)]; dims=wh; across=2;
    case 'up',   old=[-rect(:,4),rect(:,1)]; dims=wh(:,[2 1]); across=1;
    case 'down', old=rect(:,[2 1]); dims=wh(:,[2 1]); across=1;
end
inPins=cellfun(@(p)p.Inport(:),ph,'UniformOutput',false); outPins=cellfun(@(p)p.Outport(:),ph,'UniformOutput',false);
ni=cellfun(@numel,inPins); no=cellfun(@numel,outPins); oy=cell(n,1); iy=cell(n,1);
op=vertcat(outPins{:}); owner=repelem((1:n)',no); portno=(1:numel(op))'-repelem(cumsum(no)-no,no);
e=zeros(sum(ni),4); m=0;
for j=1:n
    iy{j}=offsets(inPins{j},across,old(j,2)); oy{j}=offsets(outPins{j},across,old(j,2));
    for k=1:ni(j)
        l=get_param(inPins{j}(k),'Line'); if l<0,continue;end
        src=get_param(l,'SrcPortHandle'); [found,idx]=ismember(src,op);
        if isscalar(found)&&found,m=m+1;e(m,:)=[owner(idx),j,portno(idx),k];end
    end
end
if m==0,detail='no internal edges';return;end
roots=find(cellfun(@(b)strcmp(get_param(b,'BlockType'),'Inport'),blocks));
xy=simunanju.layout.layeredLayout(n,dims,e(1:m,:),'InOffset',iy,'OutOffset',oy,'NIn',ni,'NOut',no, ...
    'RootNodes',roots,'HGap',option(opt,'HGap',70),'VGap',option(opt,'VGap',40),'OrderIterations',option(opt,'OrderIterations',8));
xy=round(xy+min(old,[],1));
switch orient
    case 'left', tl=[-xy(:,1)-wh(:,1),xy(:,2)];
    case 'up',   tl=[xy(:,2),-xy(:,1)-wh(:,2)];
    case 'down', tl=xy(:,[2 1]);
end
planned=[tl,tl+wh]; if any(abs(planned)>32760,'all'),detail='outside canvas';return;end
fixed=pos(~active,:);
if targets.restricted
    g=simunanju.layout.selectionGuard(scope,targets.names); fixed=[fixed;g.positions];
else,g=[];end
notes=find_system(scope,'SearchDepth',1,'FindAll','on','Type','annotation');
for h=reshape(notes,1,[]),a=get_param(h,'Object');p=double(a.Position);if numel(p)==4,fixed(end+1,:)=p;end,end %#ok<AGROW>
for j=1:n
    p=planned(j,:); if any(fixed(:,1)<p(3)&p(1)<fixed(:,3)&fixed(:,2)<p(4)&p(2)<fixed(:,4)),detail='fixed obstacle';return;end
end
for j=1:n, if ~isequal(planned(j,:),rect(j,:)),set_param(blocks{j},'Position',planned(j,:));end,end
% Route only complete internal trees; mixed nets may follow a moved endpoint.
inside=vertcat(inPins{:}); ls=get_param(scope,'Lines'); route=zeros(0,1);
for j=1:numel(ls)
    h=ls(j).Handle; src=get_param(h,'SrcPortHandle'); dst=get_param(h,'DstPortHandle');
    if isscalar(src)&&ismember(src,op)&&~isempty(dst)&&all(ismember(dst,inside)),route(end+1,1)=h;end %#ok<AGROW>
end
if ~isempty(route),Simulink.BlockDiagram.routeLine(route);end
if ~isempty(g)&&~isequaln(g,simunanju.layout.selectionGuard(scope,targets.names)),error('simunanju:axis:Outside','Candidate changed a protected segment.');end
changed=true;
end
function out=offsets(pins,d,lo)
out=zeros(numel(pins),1);for k=1:numel(pins),p=get_param(pins(k),'Position');out(k)=p(d)-lo;end
end
function v=option(s,k,v)
if isfield(s,k), v=s.(k);end
end
