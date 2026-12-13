function n = removeOrphanLines(sys, keep)
%REMOVEORPHANLINES Delete line segments that lost a source or a destination.
%   Programmatic delete_block does not heal a branched net the way the editor
%   does: deleting one branch of a shared net leaves the trunk with no
%   destination, and deleting a source leaves its branches with no source.
%   Those leftovers are unreachable, make diagramSignature report "dangling
%   signal", and would be saved into the model.
%
%   n = removeOrphanLines(sys)        % every orphan in this diagram
%   n = removeOrphanLines(sys,keep)   % keep these handles (pre-existing ones)
%
%   Only lines are removed. Blocks, ports, labels and parameters are untouched.
%   Callers pass the orphans that already existed before their edit as `keep`,
%   so a user's own dangling line is never deleted by a tool action.
arguments
    sys
    keep double = zeros(0,1)
end
doomed = simunanju.ops.orphanLines(sys);
doomed = doomed(~ismember(doomed(:),keep(:)));
n = 0;
for k = 1:numel(doomed)
    if ishandle(doomed(k))
        % Parent DstPortHandle also lists every descendant, including -1
        % from an orphan leaf. Never delete the still-connected siblings.
        if any(get_param(doomed(k),'DstPortHandle')>0) && any(get_param(doomed(k),'SrcPortHandle')>0)
            continue
        end
        try
            delete_line(doomed(k));
            n = n + 1;
        catch
        end
    end
end
end
