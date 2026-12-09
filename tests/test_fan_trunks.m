function test_fan_trunks()
%TEST_FAN_TRUNKS R2023b 回归：无标签同侧扇出重建为竖直干线，带标签网络不动。
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_fan_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
closeModel=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/S1'],'Position',[20 133 60 147]);
add_block('built-in/Inport',[mdl '/S2'],'Position',[20 533 60 547]);
for k=1:4
    y=40+(k-1)*100;
    add_block('built-in/Gain',[mdl '/G' num2str(k)],'Position',[220 y 280 y+30]);
    add_block('built-in/Outport',[mdl '/O' num2str(k)],'Position',[380 y 420 y+14]);
    add_line(mdl,'S1/1',['G' num2str(k) '/1'],'autorouting','on');
    add_line(mdl,['G' num2str(k) '/1'],['O' num2str(k) '/1'],'autorouting','on');
    y=540+(k-1)*100;
    add_block('built-in/Gain',[mdl '/H' num2str(k)],'Position',[220 y 280 y+30]);
    add_block('built-in/Outport',[mdl '/P' num2str(k)],'Position',[380 y 420 y+14]);
    add_line(mdl,'S2/1',['H' num2str(k) '/1'],'autorouting','on');
    add_line(mdl,['H' num2str(k) '/1'],['P' num2str(k) '/1'],'autorouting','on');
end
ph1=get_param([mdl '/S1'],'PortHandles'); root1=get_param(ph1.Outport(1),'Line');
ph2=get_param([mdl '/S2'],'PortHandles'); root2=get_param(ph2.Outport(1),'Line');
assert(numel(get_param(root1,'LineChildren'))>=4,'S1 did not form a fan tree.');
set_param(root2,'Name','labeled_fan');
sem0=simunanju.layout.diagramSignature(mdl);
% 选区限定：只允许 S2 网络时，S1 的线必须原样不动。
s1Points=get_param(root1,'Points');
partial=simunanju.layout.routeFanTrunks(mdl,["S2";"H1";"H2";"H3";"H4"]);
assert(partial==1,'Selection filter rebuilt %d fans, expected 1.',partial);
assert(isequaln(s1Points,get_param(root1,'Points')),'Selection filter touched a tree outside the set.');
% 全量再跑只应补完 S1；S2 已经是正交梳形，不重复改动。
rebuilt=simunanju.layout.routeFanTrunks(mdl);
assert(rebuilt==1,'Expected the remaining fan to be rebuilt once, got %d.',rebuilt);
assert(isequaln(sem0,simunanju.layout.diagramSignature(mdl)),'Fan rebuild changed the semantic signature.');
assert(any(lsHandle(mdl)==root2) && strcmp(get_param(root2,'Name'),'labeled_fan'),'Labeled fan lost its line or text.');
% Simulink may re-merge the new lines into a shallow tree; the geometry must
% still be a comb: four leaves and no diagonal segment anywhere in the tree.
rootAfter=get_param(ph1.Outport(1),'Line'); todo=rootAfter; leaves=0; orth=true;
while ~isempty(todo)
    x=todo(1); todo(1)=[];
    p=get_param(x,'Points');
    for j=1:size(p,1)-1
        if p(j,1)~=p(j+1,1)&&p(j,2)~=p(j+1,2), orth=false; end
    end
    kids=get_param(x,'LineChildren'); kids=kids(kids>0);
    if isempty(kids), leaves=leaves+1; else, todo=[todo(:);kids]; end %#ok<AGROW>
end
assert(leaves==4 && orth,'Fan is not a four-leaf orthogonal comb.');
[~,geoA]=simunanju.layout.diagramSignature(mdl);
assert(simunanju.layout.routeFanTrunks(mdl)>=0);
[~,geoB]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(geoA,geoB),'A repeated rebuild changed the geometry.');
fprintf('test_fan_trunks: all assertions passed\n');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end

function ls=lsHandle(mdl)
ls=find_system(mdl,'SearchDepth',1,'FindAll','on','Type','line');
end
