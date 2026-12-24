function policy=previewPolicy(scope,opt)
% Construct a reproducible scope/strategy contract before touching any copy.
fullAuto=["channel-lanes","channel-keep-fit","channel-routed","channel-fit","channel-branches", ...
    "align-ports","port-layers","classic-chain","port-layers-pitch","port-layers-balanced","port-layers-balanced-split","branch-delayed","feedback-fold","cycle-aware","anchored-columns","components","lane-refine","route-only","direct-paths","best-local","fan-trunks"];
% Small scopes finish in a fraction of the candidate loads; all winners seen on
% real small models are in this subset.
smallAuto=["align-ports","port-layers","classic-chain","port-layers-pitch","port-layers-balanced","port-layers-balanced-split","branch-delayed","feedback-fold","cycle-aware","anchored-columns","components","lane-refine","route-only","best-local","fan-trunks","compact-outer"];
regionAuto=["selection-auto","selection-route","selection-refine"];
fullRefine=["align-ports","refine-routing","refine-align","refine-overlaps","fan-trunks","fan-trees","beam-route","compact-outer","spread-parallels"];
regionRefine=["selection-route","refine-align","selection-refine"];
allowed=unique([fullAuto,regionAuto,fullRefine,regionRefine,"selection-align","height-fit", ...
    "refine-height-fit","style-only","deconflict","separate-x","separate-y","collector-fit", ...
    "local-repair","fit-and-repair","paths-and-repair","axis-flow","beam-route","port-layers-pitch","align-ports","components","sift","sift-ports","port-chains","terminal-polish","port-chains-by-signal","feedback-lanes","tight-rows","fan-two-sided","fan-trees","virtual-flow","quiet-channels","joint-terminals","pin-repair","column-grid","mirror-feedback","preserve-orientation","branch-delayed","feedback-fold","cycle-aware","spread-parallels","port-layers-balanced-joint"]);
explicit=reshape(string(opt.Strategies),1,[]);
if ~all(ismember(explicit,allowed)),error('simunanju:preview:Strategy','存在未知的候选布局。');end
if any(explicit=="port-chains-by-signal") && numel(explicit)~=1
    error('simunanju:preview:Strategy','按信号排输出块是显式显示约定，不能与要求端口按编号显示的策略混用。');
end
mode=opt.Mode;
if mode==""
    mode="auto";
    if ~isempty(explicit) && all(startsWith(explicit,"refine-") | ismember(explicit,["selection-refine","selection-align","selection-route"]))
        mode="refine";
    end
end
if ~ismember(mode,["auto","refine"]),error('simunanju:preview:Mode','单阶段须为 auto 或 refine；综合布局请在 previewLayout 指定 complete。');end
height=opt.OptimizeBlockHeights;
if isempty(height), height=true;end % Both public actions can optimize heights; callers can explicitly turn it off.
if ~isscalar(height)||~(islogical(height)||isnumeric(height))||~isreal(height)||~ismember(height,[0 1])
    error('simunanju:preview:Heights','OptimizeBlockHeights 必须为 true 或 false。');
end
t=simunanju.layout.resolveLayoutTargets(scope,opt.Selection,opt.IncludeBlocksWithoutPorts);
if isempty(explicit)
    if mode=="auto"
        if t.restricted,modes=regionAuto;else
            if numel(t.names)<=40,modes=smallAuto;else,modes=fullAuto;end
        end
        % Do not silently straighten a deliberately leftward/vertical graph into
        % rightward columns. Non-port blocks without pins are not direction hints.
        direction=uniformDirection(scope,t.names);
        if ismember(direction,["left","up","down"])
            if t.restricted,modes=["axis-flow","selection-route","selection-refine"];
            else,modes=["axis-flow","route-only","local-repair"];end
        end
        if height, modes=["height-fit",modes];end
    else
        if t.restricted
            modes=regionRefine;
        else
            modes=fullRefine;
            if numel(t.names)>40, modes=modes(modes~="compact-outer"); end
            if numel(t.names)<=200, modes=[modes,"fan-two-sided","quiet-channels"]; end
        end
        if height, modes=["refine-height-fit",modes];end
    end
    modes=["pin-repair",modes];
else
    modes=explicit;
    if mode=="refine" && any(~ismember(modes,[fullRefine,regionRefine,"selection-align","refine-height-fit","style-only","fan-two-sided","quiet-channels","pin-repair"]))
        error('simunanju:preview:Mode','改进布局不能调用任意全图重排策略。');
    end
    if t.restricted
        % Map whole-layer intent to the induced graph; NEVER run a whole-layer
        % writer just because selection contains a single block or no-port items.
        for k=1:numel(modes)
            v=modes(k);
            if ismember(v,["route-only","refine-routing","direct-paths","spread-parallels"]), modes(k)="selection-route";
            elseif ismember(v,["refine-overlaps","local-repair","best-local","deconflict","separate-x","separate-y"]),modes(k)="selection-refine";
            elseif ismember(v,["anchored-columns","lane-refine","align-ports"]),modes(k)="selection-align";
            elseif ismember(v,["collector-fit","fit-and-repair","paths-and-repair"]),modes(k)="height-fit";
            elseif v=="compact-outer",modes(k)="selection-refine";
            elseif ~ismember(v,["axis-flow","sift","sift-ports","port-chains","port-chains-by-signal","feedback-lanes"]) && ismember(v,fullAuto),modes(k)="selection-auto";
            end
        end
    end
end
% The numbered-chain candidate reads the complete terminal-to-terminal graph;
% never infer chains across a region boundary or rearrange an existing refine scope.
% Leave the prior candidates (and their seeded polishes) in their original order.
if isempty(explicit) && mode=="auto" && ~t.restricted && direction=="right"
    modes=[modes,"port-chains","terminal-polish"];
end
if opt.ApplyStyle && ~isempty(fieldnames(opt.Style)),modes=[modes,"style-only"]; end
policy=struct('mode',char(mode),'restricted',t.restricted,'requested',t.requested, ...
    'names',t.names,'excluded',t.excluded,'optimizeHeight',logical(height),'modes',unique(modes,'stable'));
end

function direction=uniformDirection(scope,names)
% A portless document block has no data-flow direction. Do not let it veto
% the orientation of a connected layer. Mixed connected diagrams are unknown.
direction=""; if isempty(names),return;end
paths=cellstr(string(scope)+"/"+names(:)); orientation=get_param(paths,'Orientation');
if all(strcmp(orientation,'right')),direction="right";return;end
pins=get_param(paths,'PortHandles');
active=~cellfun(@(p)isempty(p.Inport)&&isempty(p.Outport),pins);
choices=unique(string(orientation(active)));
if nnz(active)>=3 && isscalar(choices),direction=choices;end
end
