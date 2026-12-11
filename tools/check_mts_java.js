// Original Java 8 Nashorn test adapter. SoftTuning loads real raw SysEx frames.
var tests = JSON.parse(String(new java.lang.String(java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(arguments[0])), java.nio.charset.StandardCharsets.UTF_8)));
var SoftTuning = Java.type('com.sun.media.sound.SoftTuning');
var results = [];
tests.forEach(function(test) {
  var synth = new SoftTuning();
  test.messages.forEach(function(hex) {
    var b = [];
    for (var i=0; i<hex.length; i+=2) {
      var v = parseInt(hex.substring(i,i+2),16);
      b.push(v>127 ? v-256 : v);
    }
    synth.load(Java.to(b,'byte[]'));
  });
  results.push(Java.from(synth.getTuning()));
});
print(JSON.stringify({version:String(java.lang.System.getProperty('java.runtime.version')),cents:results}));
