package com.nocturne.piano

import android.graphics.Color
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.nocturne.piano.model.nearestCInWindow
import com.nocturne.piano.ui.NocturneRoot

class MainActivity : ComponentActivity() {
    private val viewModel: NocturneViewModel by viewModels()
    private val physicalNotes = mutableMapOf<Int, Int>()
    private var spacePedalHeld = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
        )
        setContent {
            NocturneRoot(viewModel)
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (!viewModel.isPlayScreenActive) {
            return super.onKeyDown(keyCode, event)
        }
        val offset = physicalKeyOffsets[keyCode]
        val hasCommandModifier =
            event.isCtrlPressed || event.isAltPressed || event.isMetaPressed
        if (keyCode == KeyEvent.KEYCODE_SPACE && !hasCommandModifier) {
            if (event.repeatCount == 0 && !spacePedalHeld) {
                spacePedalHeld = true
                viewModel.sustainPointerDown()
            }
            return true
        }
        if (offset != null && !hasCommandModifier) {
            if (event.repeatCount == 0 && !physicalNotes.containsKey(keyCode)) {
                val state = viewModel.uiState.value
                val anchorC = nearestCInWindow(
                    state.keyboardStartWhite,
                    state.keyboardVisibleWhiteKeys,
                )
                val midi = (anchorC + offset).coerceIn(21, 108)
                physicalNotes[keyCode] = midi
                viewModel.userNoteOn(midi, state.baseVelocity)
            }
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_SPACE && spacePedalHeld) {
            spacePedalHeld = false
            viewModel.sustainPointerUp()
            return true
        }
        val midi = physicalNotes.remove(keyCode)
        if (midi != null) {
            viewModel.userNoteOff(midi)
            return true
        }
        return super.onKeyUp(keyCode, event)
    }

    override fun onStop() {
        physicalNotes.values.forEach(viewModel::userNoteOff)
        physicalNotes.clear()
        if (spacePedalHeld) {
            spacePedalHeld = false
            viewModel.clearSustain()
        }
        super.onStop()
    }

    private companion object {
        val physicalKeyOffsets = mapOf(
            KeyEvent.KEYCODE_Z to 0,
            KeyEvent.KEYCODE_S to 1,
            KeyEvent.KEYCODE_X to 2,
            KeyEvent.KEYCODE_D to 3,
            KeyEvent.KEYCODE_C to 4,
            KeyEvent.KEYCODE_V to 5,
            KeyEvent.KEYCODE_G to 6,
            KeyEvent.KEYCODE_B to 7,
            KeyEvent.KEYCODE_H to 8,
            KeyEvent.KEYCODE_N to 9,
            KeyEvent.KEYCODE_J to 10,
            KeyEvent.KEYCODE_M to 11,
            KeyEvent.KEYCODE_Q to 12,
            KeyEvent.KEYCODE_2 to 13,
            KeyEvent.KEYCODE_W to 14,
            KeyEvent.KEYCODE_3 to 15,
            KeyEvent.KEYCODE_E to 16,
            KeyEvent.KEYCODE_R to 17,
            KeyEvent.KEYCODE_5 to 18,
            KeyEvent.KEYCODE_T to 19,
            KeyEvent.KEYCODE_6 to 20,
            KeyEvent.KEYCODE_Y to 21,
            KeyEvent.KEYCODE_7 to 22,
            KeyEvent.KEYCODE_U to 23,
            KeyEvent.KEYCODE_I to 24,
        )
    }
}
