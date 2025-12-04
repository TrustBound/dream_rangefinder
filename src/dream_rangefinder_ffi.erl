-module(dream_rangefinder_ffi).
-export([run_command/1, run_command_with_output/1, current_timestamp_ms/0, current_iso_timestamp/0]).

%% Run a shell command and return the exit code
run_command(Command) ->
    BinaryCommand = unicode:characters_to_list(Command),
    Port = open_port({spawn, "/bin/sh -c '" ++ escape_quotes(BinaryCommand) ++ "'"},
                     [exit_status, stderr_to_stdout, binary]),
    wait_for_exit(Port).

wait_for_exit(Port) ->
    receive
        {Port, {exit_status, Status}} ->
            Status;
        {Port, {data, _Data}} ->
            %% Ignore output, just wait for exit
            wait_for_exit(Port)
    after 300000 -> %% 5 minute timeout
        port_close(Port),
        1
    end.

%% Run a shell command and return both exit code and output
run_command_with_output(Command) ->
    BinaryCommand = unicode:characters_to_list(Command),
    Port = open_port({spawn, "/bin/sh -c '" ++ escape_quotes(BinaryCommand) ++ "'"},
                     [exit_status, stderr_to_stdout, binary]),
    collect_output(Port, []).

collect_output(Port, Acc) ->
    receive
        {Port, {exit_status, Status}} ->
            Output = iolist_to_binary(lists:reverse(Acc)),
            {Status, Output};
        {Port, {data, Data}} ->
            collect_output(Port, [Data | Acc])
    after 300000 -> %% 5 minute timeout
        port_close(Port),
        Output = iolist_to_binary(lists:reverse(Acc)),
        {1, Output}
    end.

escape_quotes(Str) ->
    lists:flatten(string:replace(Str, "'", "'\"'\"'", all)).

%% Get current timestamp in milliseconds
current_timestamp_ms() ->
    erlang:system_time(millisecond).

%% Get current timestamp as ISO 8601 string
current_iso_timestamp() ->
    {{Year, Month, Day}, {Hour, Min, Sec}} = calendar:universal_time(),
    list_to_binary(io_lib:format("~4..0B-~2..0B-~2..0B", [Year, Month, Day])).

