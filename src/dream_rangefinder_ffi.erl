-module(dream_rangefinder_ffi).
-export([run_command/1, run_command_with_output/1]).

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

