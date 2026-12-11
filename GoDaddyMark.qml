import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

// GoDaddy's mark, drawn as one themed monochrome shape the way the built-in
// Tailscale widget draws its own: tinted by the bar, not GoDaddy's colours.
//
// The outline is Simple Icons' "godaddy" path (CC0-1.0, simple-icons 13.21.0)
// in its 24-unit box. Its compact arc flags ("01-1.546") are written out in
// full here, because Qt's path parser reads "01" as one number. The mark is
// GoDaddy's trademark; it is used only to say which service this plugin is for.
Item {
  id: root

  property real size: 18
  property color color: Commons.Color.foreground

  implicitWidth: size
  implicitHeight: size
  width: size
  height: size

  Shape {
    anchors.fill: parent
    antialiasing: true
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      fillColor: root.color
      fillRule: ShapePath.WindingFill
      strokeWidth: 0
      strokeColor: "transparent"
      scale: Qt.size(root.size / 24, root.size / 24)

      PathSvg {
        path: "M 20.702 2.29 c -2.494 -1.554 -5.778 -1.187 -8.706 .654 C 9.076 1.104 5.79 .736 3.3 2.29 c -3.941 2.463 -4.42 8.806 -1.07 14.167 2.47 3.954 6.333 6.269 9.77 6.226 3.439 .043 7.301 -2.273 9.771 -6.226 3.347 -5.361 2.872 -11.704 -1.069 -14.167 z M 4.042 15.328 a 12.838 12.838 0 0 1 -1.546 -3.541 10.12 10.12 0 0 1 -.336 -3.338 c .15 -1.98 .956 -3.524 2.27 -4.345 1.315 -.822 3.052 -.87 4.903 -.137 .281 .113 .556 .24 .825 .382 A 15.11 15.11 0 0 0 7.5 7.54 c -2.035 3.255 -2.655 6.878 -1.945 9.765 a 13.247 13.247 0 0 1 -1.514 -1.98 z m 17.465 -3.541 a 12.866 12.866 0 0 1 -1.547 3.54 13.25 13.25 0 0 1 -1.513 1.984 c .635 -2.589 .203 -5.76 -1.353 -8.734 a .39 .39 0 0 0 -.563 -.153 l -4.852 3.032 a .397 .397 0 0 0 -.126 .546 l .712 1.139 a .395 .395 0 0 0 .547 .126 l 3.145 -1.965 c .101 .306 .203 .606 .28 .916 .296 1.086 .41 2.214 .335 3.337 -.15 1.982 -.956 3.525 -2.27 4.347 a 4.437 4.437 0 0 1 -2.25 .65 h -.101 a 4.432 4.432 0 0 1 -2.25 -.65 c -1.314 -.822 -2.121 -2.365 -2.27 -4.347 -.074 -1.123 .039 -2.251 .335 -3.337 a 13.212 13.212 0 0 1 4.05 -6.482 10.148 10.148 0 0 1 2.849 -1.765 c 1.845 -.733 3.586 -.685 4.9 .137 1.316 .822 2.122 2.365 2.271 4.345 a 10.146 10.146 0 0 1 -.33 3.334 z"
      }
    }
  }
}
