function test_more_compare_contract()
%TEST_MORE_COMPARE_CONTRACT Check the native evidence contract and its guards.
root=string(tempname); cleanup=onCleanup(@()rmdirQuiet(root));
manifest=compare_more_snj(root,"contract",["slrgex_fuelsys" "slrgex_f14"]);
assert(strcmp(manifest.status,'UNVERIFIED'));
assert(strcmp(manifest.nativeEntryPoint,'simunanju.previewLayout'));
assert(manifest.settings.noMoReDependency && manifest.seed==7);
assert(isfile(fullfile(root,'manifest.json')));
for name=["slrgex_fuelsys" "slrgex_f14"]
    d=fullfile(root,'cases',name);
    assert(isfile(fullfile(d,'input.json'))&&isfile(fullfile(d,'reference.json'))&&isfile(fullfile(d,'simunanju.json')));
    row=jsondecode(fileread(fullfile(d,'simunanju.json')));
    assert(strcmp(row.product,'SimuNanju')&&strcmp(row.entryPoint,'')&&~row.accepted);
    assert(contains(row.reason,'does not run'));
end
% A contract package with duplicate or missing model IDs must not pass.
report=check_more_pareto(fullfile(root,'manifest.json'));
assert(~report.pass&&~report.exactModelSet);
% An empty model set is rejected before an evidence package can be created.
emptyRoot=string(tempname); emptyCleanup=onCleanup(@()rmdirQuiet(emptyRoot));
didReject=false;
try
    compare_more_snj(emptyRoot,"contract",strings(0,1));
catch ME
    didReject=strcmp(ME.identifier,'simunanju:moreCompare:ModelIds');
end
assert(didReject);
fprintf('test_more_compare_contract: all assertions passed\n');
end
function rmdirQuiet(path)
if isfolder(path),rmdir(path,'s');end
end
