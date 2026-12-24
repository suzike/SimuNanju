function [ok,why]=validatePlacement(mode,before,after,semantic,policy,opts)
% Validate the candidate actually stored by Simulink, not proposed coordinates.
% Positions are sorted by the same root-relative block paths in both snapshots.
ok=false; why=''; a=before.positions; b=after.positions;
if ~isequal(size(a),size(b)),why='块数或矩形数不一致';return;end
if isempty(a),ok=true;return;end
whA=a(:,3:4)-a(:,1:2); whB=b(:,3:4)-b(:,1:2); types=string(cellfun(@(x)x{2},semantic.blocks,'UniformOutput',false));
ports=ismember(types,["Inport","Outport"]); dx=b(:,1)-a(:,1); dy=b(:,2)-a(:,2); resized=any(whA~=whB,2);
if any(whA(:,1)~=whB(:,1)),why='不允许改变块宽';return;end
if ~policy.optimizeHeight && any(resized),why='关闭块高优化时改变了尺寸';return;end
if any(resized & ~ismember(types,simunanju.layout.resizableTypes())),why='不支持的块类型被缩放';return;end
if any(b(:,4)<=b(:,2)),why='出现无效的块高';return;end
if mode=="refine-height-fit" || mode=="height-fit"
    if any(dx) || any(dy(~resized)),why='块高候选移动了不应移动的块';return;end
elseif mode=="joint-terminals"
    movable=ismember(types,["Constant","Ground","Sin","Step","SignalGenerator","From", ...
        "Terminator","Scope","Display","ToWorkspace"]);
    if any(resized) || any(~movable & (dx~=0 | dy~=0)) || ~any(dx~=0 | dy~=0)
        why='只允许平移可用的端点块，不能改变接口、核心块或尺寸';return
    end
elseif mode=="pin-repair"
    if any(resized) || any(ports & (dx~=0 | dy~=0))
        why='端点修复不得移动接口块或改变块尺寸';return
    end
    tag=ismember(types,["Goto","From"]); moved=dx~=0 | dy~=0;
    if any(moved & ~tag),why='端点修复仅允许移动 Goto/From 标签块';return;end
    if strcmp(policy.mode,'refine')
        for i=reshape(find(moved),1,[])
            if ~simunanju.layout.withinRefineShift(a,i,[dx(i) dy(i)],types(i),opts.RefineMaxShift)
                why='端点修复超出原始碰撞或端口对齐范围';return
            end
        end
    end
elseif ismember(mode,["refine-align","selection-align"])
    if any(dx)||any(resized)||any(abs(dy)>opts.RefineMaxShift)||any(dy(ports)),why='微调超过位移上限或改变固定轴/端口';return;end
elseif ismember(mode,["refine-routing","style-only","selection-route","fan-trunks","fan-trees","beam-route","feedback-lanes","fan-two-sided","quiet-channels","compact-outer","spread-parallels"])
    if ~isequal(a,b),why='仅走线或样式候选移动了块';return;end
elseif mode=="refine-overlaps" || (strcmp(policy.mode,'refine') && mode=="selection-refine")
    if ~simunanju.layout.retainsPlacement(a,b,find(ports)),why='精修超出固定块、尺寸或 50 像素约束';return;end
end
ok=true;
end
