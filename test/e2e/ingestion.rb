require 'json'
require 'net/http'
require 'open3'
require 'socket'
require 'tmpdir'
require 'zlib'

PROJECT = '42'
KEY = '0123456789abcdef0123456789abcdef'
FIXTURE = File.join(__dir__, 'capture.cjs')
ROOT = File.expand_path('../..', __dir__)

def run!(*command, **options)
  out, err, status = Open3.capture3(*command, **options)
  raise "#{command.first} failed: #{err}\n#{out}" unless status.success?

  out.strip
end

def expect(actual, expected)
  raise "Expected #{expected.inspect}, got #{actual.inspect}" unless actual == expected
end

def with_server(binary, db, port)
  log = "#{binary}.log"
  env = { 'BLOODTRAIL_PROJECT_ID' => PROJECT, 'BLOODTRAIL_PUBLIC_KEY' => KEY,
          'BLOODTRAIL_DB' => db, 'BLOODTRAIL_PORT' => port.to_s }
  pid = Process.spawn(env, binary, out: log, err: [:child, :out])
  begin
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
    loop do
      result = Process.waitpid(pid, Process::WNOHANG)
      if result
        pid = nil
        raise "Server exited before listening: #{File.read(log)}"
      end
      begin
        Socket.tcp('127.0.0.1', port, connect_timeout: 0.2, &:close)
        break
      rescue Errno::ECONNREFUSED
        raise "Server did not listen: #{File.read(log)}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 0.02
      end
    end
    yield
  ensure
    if pid
      begin
        Process.kill('TERM', pid)
      rescue Errno::ESRCH
        # The process already exited.
      ensure
        Process.waitpid(pid)
      end
    end
  end
end

def submit(port, body, project: PROJECT, query: "sentry_key=#{KEY}", encoding: nil)
  http = Net::HTTP.new('127.0.0.1', port, nil)
  http.open_timeout = 2
  http.read_timeout = 5
  uri = "/api/#{project}/envelope/?#{query}"
  headers = { 'Content-Type' => 'application/x-sentry-envelope' }
  headers['Content-Encoding'] = encoding if encoding
  http.post(uri, body, headers).code.to_i
end

def envelope(id, length: false)
  event = JSON.generate(event_id: id, exception: { values: [{ type: 'Error', value: "test \u2603" }] })
  item = { type: 'event' }
  item[:length] = event.bytesize if length
  [JSON.generate(event_id: id), JSON.generate(item), event].join("\n")
end

Dir.mktmpdir('bloodtrail-e2e-') do |dir|
  binary = File.join(dir, 'bloodtrail')
  db = File.join(dir, 'events.sqlite3')
  port = TCPServer.open('127.0.0.1', 0) { |socket| socket.addr[1] }
  run!('blood', 'build', '-o', binary, chdir: ROOT)

  incompatible = File.join(dir, 'incompatible.sqlite3')
  run!('sqlite3', incompatible, 'CREATE TABLE events (project_id TEXT, event_id TEXT, payload TEXT)')
  env = { 'BLOODTRAIL_PROJECT_ID' => PROJECT, 'BLOODTRAIL_PUBLIC_KEY' => KEY,
          'BLOODTRAIL_DB' => incompatible, 'BLOODTRAIL_PORT' => port.to_s }
  rejected = Process.spawn(env, binary, out: File::NULL, err: File::NULL)
  begin
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    until Process.waitpid(rejected, Process::WNOHANG)
      raise 'Server did not reject the incompatible database' if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

      sleep 0.02
    end
    expect($?.exitstatus, 1)
    rejected = nil
  ensure
    if rejected
      Process.kill('TERM', rejected) rescue Errno::ESRCH
      Process.waitpid(rejected) rescue Errno::ECHILD
    end
  end

  ids = with_server(binary, db, port) do
    dsn = "http://#{KEY}@127.0.0.1:#{port}/#{PROJECT}"
    JSON.parse(run!({ 'SENTRY_DSN' => dsn }, 'node', FIXTURE))
  end

  with_server(binary, db, port) do
    rows = JSON.parse(run!('sqlite3', '-json', db, 'SELECT project_id, event_id, payload FROM events'))
    expect(rows.map { |row| row.fetch('project_id') }.uniq, [PROJECT])
    expect(rows.map { |row| row.fetch('event_id') }.sort, ids.values.sort)
    payloads = rows.to_h { |row| [row.fetch('event_id'), JSON.parse(row.fetch('payload'))] }
    payload = payloads.fetch(ids.fetch('id'))
    value_only = payloads.fetch(ids.fetch('valueOnlyId')).fetch('exception').fetch('values').first
    expect(value_only.fetch('value'), 'Value-only exception')
    exception = payload.fetch('exception').fetch('values').first
    expect(exception.fetch('value'), 'Bloodtrail end-to-end exception')
    raise 'Missing exception stack frames' if exception.fetch('stacktrace').fetch('frames').empty?

    body = envelope('1' * 32, length: true)
    expect(submit(port, body, project: '999'), 404)
    expect(submit(port, body, query: 'sentry_key=wrong'), 403)
    expect(submit(port, body, query: "sentry_key=#{KEY}&sentry_key=wrong"), 403)
    expect(submit(port, body.delete_suffix('}')), 400)
    expect(submit(port, body.sub(/}\z/, ']')), 400)
    expect(submit(port, body.sub('1' * 32, '3' * 32)), 400)
    expect(submit(port, body + "\n{}"), 400)
    expect(submit(port, 'not gzip', encoding: 'gzip'), 400)
    expect(submit(port, 'x' * (1_048_576 + 1)), 413)
    expect(run!('sqlite3', db, 'SELECT count(*) FROM events'), '2')

    compressed = Zlib.gzip(body)
    expect(submit(port, compressed, encoding: 'gzip'), 200)
    expect(submit(port, compressed, encoding: 'gzip'), 200)
    expect(submit(port, body.sub('test', 'else')), 409)
    expect(run!('sqlite3', db, 'SELECT count(*) FROM events'), '3')

    File.rename(db, "#{db}.original")
    Dir.mkdir(db)
    expect(submit(port, envelope('2' * 32)), 503)
    expect(run!('sqlite3', "#{db}.original", 'SELECT count(*) FROM events'), '3')
  end
  puts 'PASS: live Sentry SDK, restart, invalid requests, gzip, retry, and SQLite failure'
end
