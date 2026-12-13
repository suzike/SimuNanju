function test_complete_layout()
%TEST_COMPLETE_LAYOUT Run the complete-layout integration suite from run_regressions.
results=run(matlab.unittest.TestSuite.fromClass(?CompleteLayoutTest));
failed=results(~[results.Passed]);
if isempty(results) || ~isempty(failed)
    messages=string({failed.Name});
    for k=1:numel(failed)
        records=failed(k).Details.DiagnosticRecord;
        if ~isempty(records),messages(k)=messages(k)+newline+string(records(end).Report);end
    end
    error('simunanju:test:CompleteLayout','Incomplete or failed cases: %s',strjoin(messages,newline));
end
fprintf('Complete Layout: %d/%d passed.\n',numel(results),numel(results));
end
