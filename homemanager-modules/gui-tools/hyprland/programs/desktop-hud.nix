{ config, lib, pkgs, ... }:
let
  palette = config.colorScheme.palette;
  data = pkgs.writeShellApplication {
    name = "desktop-hud-data";
    runtimeInputs = [ pkgs.python3 pkgs.gh ];
    text = ''exec ${lib.getExe pkgs.python3} ${./desktop-hud/data.py} "$@"'';
  };
  qml = pkgs.writeText "desktop-hud.qml" ''
    import QtQuick
    import QtQuick.Layouts
    import Quickshell
    import Quickshell.Io
    import Quickshell.Wayland

    ShellRoot {
      id: root
      property date now: new Date()
      property var weather: null
      property var github: null
      Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
      Timer { interval: 1800000; running: true; repeat: true; triggeredOnStart: true; onTriggered: weatherProcess.running = true }
      Timer { interval: 900000; running: true; repeat: true; triggeredOnStart: true; onTriggered: githubProcess.running = true }
      Process {
        id: weatherProcess
        command: ["${lib.getExe data}", "weather"]
        stdout: StdioCollector { onStreamFinished: { try { root.weather = JSON.parse(text) } catch (e) {} } }
      }
      Process {
        id: githubProcess
        command: ["${lib.getExe data}", "github"]
        stdout: StdioCollector { onStreamFinished: { try { root.github = JSON.parse(text) } catch (e) {} } }
      }
      Variants {
        model: Quickshell.screens
        PanelWindow {
          required property var modelData
          screen: modelData
          anchors { top: true; bottom: true; left: true; right: true }
          color: "transparent"
          exclusionMode: ExclusionMode.Ignore
          WlrLayershell.layer: WlrLayer.Bottom
          mask: Region { item: recentRows }
          property color ink: "#${palette.base05}"
          property color accent: "#${palette.base0E}"
          Column {
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 65 }
            spacing: 0
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDate(root.now, "dddd d MMMM"); color: ink; font.family: "IBM Plex Sans"; font.pixelSize: 26; font.bold: true }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatTime(root.now, "hh:mm AP"); color: ink; font.family: "IBM Plex Sans"; font.pixelSize: Math.min(160, parent.parent.width * 0.12); font.bold: true }
          }
          Column {
            anchors { left: parent.left; top: parent.top; leftMargin: 60; topMargin: 80 }
            width: Math.min(340, parent.width * 0.25); spacing: 9
            Text { text: "W E A T H E R"; color: ink; font.family: "IBM Plex Mono"; font.bold: true; font.pixelSize: 12 }
            Rectangle { width: parent.width; height: 1; color: ink; opacity: 0.35 }
            Row {
              spacing: 12
              Text { text: root.weather ? root.weather.temp + "°F" : "—°"; color: ink; font.family: "IBM Plex Sans"; font.pixelSize: 60; font.bold: true }
              Column {
                anchors.verticalCenter: parent.verticalCenter
                Text { text: root.weather ? root.weather.description : "Weather unavailable"; color: ink; font.pixelSize: 15 }
                Text { text: root.weather ? "Feels " + root.weather.feels + "°F · Humidity " + root.weather.humidity + "%" : ""; color: ink; opacity: 0.7; font.pixelSize: 12 }
              }
            }
            Row {
              spacing: 22
              Repeater {
                model: root.weather ? root.weather.days : []
                Column {
                  required property var modelData
                  Text { text: Qt.formatDate(new Date(modelData.date + "T12:00:00"), "ddd"); color: ink; opacity: 0.7; font.pixelSize: 12 }
                  Text { text: modelData.temp + "°F"; color: ink; font.bold: true; font.pixelSize: 16 }
                }
              }
            }
          }
          Column {
            anchors { right: parent.right; bottom: parent.bottom; rightMargin: 70; bottomMargin: 70 }
            width: 450; spacing: 9
            Text { text: root.github ? "G I T H U B  ·  @" + root.github.login : "G I T H U B"; color: ink; font.family: "IBM Plex Mono"; font.pixelSize: 12; font.bold: true }
            Rectangle { width: parent.width; height: 1; color: ink; opacity: 0.35 }
            Row {
              spacing: 20
              Row {
                spacing: 3
                Repeater {
                  model: root.github ? root.github.weeks : []
                  Column {
                    required property var modelData
                    spacing: 3
                    Repeater {
                      model: modelData.contributionDays
                      Rectangle {
                        required property var modelData
                        width: 14; height: 14; radius: 3
                        color: modelData.contributionCount > 0 ? accent : ink
                        opacity: modelData.contributionCount === 0 ? 0.15 : Math.min(1, 0.35 + modelData.contributionCount * 0.13)
                      }
                    }
                  }
                }
              }
              Column {
                spacing: 3
                Text { text: root.github ? root.github.total + " contributions / year" : "Sign in with gh auth login"; color: ink; font.pixelSize: 16; font.bold: true }
                Text { text: root.github ? root.github.repos + " repos  ·  " + root.github.stars + " stars" : ""; color: ink; font.pixelSize: 13 }
                Text { text: root.github ? root.github.followers + " followers" : ""; color: ink; font.pixelSize: 13 }
              }
            }
            Text { text: "Recent pull requests"; color: ink; opacity: 0.7; font.pixelSize: 12; visible: root.github && root.github.recent.length > 0 }
            Column {
              id: recentRows
              width: parent.width
              spacing: 2
              Repeater {
                model: root.github ? root.github.recent : []
                Item {
                  id: recentRow
                  required property var modelData
                  width: recentRows.width
                  height: rowContent.implicitHeight
                  Row {
                    id: rowContent
                    spacing: 8
                    opacity: hover.containsMouse ? 0.75 : 1
                    Text { width: 105; text: recentRow.modelData.repo.split("/").pop(); color: ink; opacity: 0.7; font.pixelSize: 12; elide: Text.ElideRight }
                    Text { width: 260; text: recentRow.modelData.message; color: ink; font.pixelSize: 12; elide: Text.ElideRight }
                    Text { text: Qt.formatDate(new Date(recentRow.modelData.date), "MMM d"); color: ink; opacity: 0.7; font.pixelSize: 12 }
                  }
                  MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Qt.openUrlExternally(recentRow.modelData.url)
                  }
                }
              }
            }
          }
        }
      }
    }
  '';
in {
  config = lib.mkIf config.hyprland-hm-config.enable {
    systemd.user.services.desktop-hud = {
      Unit = { Description = "Desktop clock, weather and GitHub activity"; After = [ "graphical-session.target" ]; PartOf = [ "graphical-session.target" ]; };
      Install.WantedBy = [ "graphical-session.target" ];
      Service = { ExecStart = "${lib.getExe pkgs.quickshell} -p ${qml}"; Restart = "on-failure"; RestartSec = 5; };
    };
  };
}
