function [count,restore] = normalizeOrientation(scope,names)
%NORMALIZEORIENTATION Flip mirror-image blocks so their ports face the flow.
%   A block drawn with Orientation='left' has its INPUT pins on the right and
%   its OUTPUT pins on the left. Placing it in a left-to-right column makes
%   every wire loop around it: on slrgex_sf_climate_control five such blocks
%   produced 82 crossings against 4 in the shipped layout. Two right-facing
%   ports cannot be connected without a loop at ANY x ordering, so the only
%   clean fix is to mirror one of the two blocks.
%
%   Orientation is graphical: Simulink keeps port numbers and connectivity, so
%   parameters, signal identity and simulation are unchanged. Only 'left' is
%   flipped; vertical orientations are left to the axis-flow layout.
%
%   [count,restore] = normalizeOrientation(scope,names)
%   names: [] / {} / strings(0,1) means every direct child.
%   restore is a zero-argument closure that puts the originals back.

arguments
    scope
    names = []
end
scope = getfullname(get_param(scope,'Handle'));
if isempty(names)
    bs = find_system(scope,'SearchDepth',1,'FollowLinks','off','LookUnderMasks','none', ...
        'LookInsideSubsystemReference','off','MatchFilter',@Simulink.match.allVariants, ...
        'Type','block','Parent',scope);
else
    rel = string(names);
    bs = cellstr(scope + "/" + rel(:));
end
bs = bs(:);
flipped = {};
for k = 1:numel(bs)
    b = bs{k};
    try
        if ~strcmp(get_param(b,'Orientation'),'left'), continue; end
        % Port blocks are positioned explicitly later; leave their orientation.
        if any(strcmp(get_param(b,'BlockType'),{'Inport','Outport'})), continue; end
        % Orientation is a graphical mirror also for masked/library subsystems:
        % Simulink keeps port numbers, parameters and connectivity. Some
        % protected instances may refuse the write; the enclosing try keeps
        % those untouched instead of rejecting the whole candidate.
        set_param(b,'Orientation','right');
        flipped{end+1,1} = b; %#ok<AGROW>
    catch
        % A block that refuses the write simply keeps its orientation.
    end
end
count = numel(flipped);
restore = @() restoreAll(flipped);
end

function restoreAll(flipped)
for k = 1:numel(flipped)
    b = flipped{k};
    if getSimulinkBlockHandle(b) > 0
        try
            set_param(b,'Orientation','left');
        catch
        end
    end
end
end
