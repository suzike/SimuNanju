function moveBlock(ctx, blk, newPos)
%MOVEBLOCK 移动一个块，并为同一个块登记撤销/重做。
if ctx.DryRun
    return
end
h = get_param(blk, 'Handle');
oldPos = get_param(h, 'Position');
if isequal(oldPos, newPos)
    return
end
name = "移动 " + string(get_param(h, 'Name'));
undoMove = @() set_param(h, 'Position', oldPos);
redoMove = @() set_param(h, 'Position', newPos);
redoMove();
try
    ctx.push(name, undoMove, redoMove);
catch ME
    % 写回成功但登记失败时，本步还不属于事务，必须在这里恢复。
    try
        undoMove();
    catch restoreError
        ME = addCause(ME, restoreError);
    end
    rethrow(ME);
end
end
