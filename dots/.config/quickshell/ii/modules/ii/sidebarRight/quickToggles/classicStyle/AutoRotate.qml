import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.modules.common.widgets
import qs.services

QuickToggleButton {
    id: root
    property var rotate: AutoRotateToggle {}
    toggled: rotate.toggled
    buttonIcon: rotate.icon
    onClicked: rotate.mainAction()
    StyledToolTip {
        text: Translation.tr("Auto-rotate")
    }
}
